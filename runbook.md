# Runbook - Project 7 (zero-data-loss app upgrade)

Every procedure below is copy-paste. Run all of them from the repo root, in ONE shell:

```bash
cd ~/clo835-project && source ./lib.sh     # gives you $STUDENT_ID $NAMESPACE $DOCKERHUB_USER $IMAGE_REPO, render(), k()
```

## 1. Stand up everything
```bash
./bootstrap.sh                                   # kind: ./bootstrap.sh   |  kubeadm/AWS: SKIP_KIND=1 STORAGE_CLASS=local-path ./bootstrap.sh
kubectl get all,pvc,secret,cm -n $NAMESPACE
kubectl get pods -n $NAMESPACE -o wide           # mysql + notes-app pods must be on the worker
curl -s localhost:$APP_PORT | head -3            # must show: Served by <id> - app v1 - schema v1
./rowcount.sh                                    # row-count proof (total_rows / non_null_body / schema_version)
```

## 2. Take a pre-upgrade backup
```bash
export TS=$(date +%Y%m%d-%H%M%S); export BACKUP_TS=$TS
render manifests/60-backup-job.yaml | kubectl apply -f -
kubectl wait -n $NAMESPACE --for=condition=complete job/backup-$STUDENT_ID-$TS --timeout=120s
kubectl logs -n $NAMESPACE job/backup-$STUDENT_ID-$TS                       # prints file size + "notes rows in dump: N"
kubectl exec -n $NAMESPACE backup-reader -- grep -c '^INSERT INTO `notes`' /backup/notesdb-$TS.sql   # must equal total_rows
kubectl exec -n $NAMESPACE backup-reader -- grep -i 'instructor' /backup/notesdb-$TS.sql             # prove the instructor's rows are inside
kubectl cp -n $NAMESPACE backup-reader:/backup/notesdb-$TS.sql ./notesdb-$TS.sql                     # copy off to the host
```

## 3. Upgrade v1 -> v2
```bash
kubectl delete job -n $NAMESPACE migrate-v2 --ignore-not-found
TARGET=2 render manifests/40-migrate-job.yaml | kubectl apply -f -
kubectl wait -n $NAMESPACE --for=condition=complete job/migrate-v2 --timeout=180s     # takes ~35 s (SLEEP(30) window)
kubectl set image -n $NAMESPACE deployment/notes-app app=$DOCKERHUB_USER/$IMAGE_REPO:v2
kubectl rollout status -n $NAMESPACE deployment/notes-app --timeout=120s
```
(The v2 pods stay NotReady until schema_version = 2 - that is the readiness gate.)

## 4. Detect the data damage
```bash
./rowcount.sh                        # compare with step 1/3 numbers: total_rows same, non_null_content now ~10
kubectl exec -n $NAMESPACE deploy/mysql -- bash -c 'export MYSQL_PWD="$MYSQL_ROOT_PASSWORD"; mysql -uroot notesdb -e "SELECT id,author,content FROM notes WHERE id>10 AND content IS NULL LIMIT 5; SELECT COUNT(*) AS rows_with_null_content FROM notes WHERE content IS NULL;"'
```

## 5. Roll back the app image
```bash
./rowcount.sh                                   # FIRST look at schema_version
kubectl rollout resume -n $NAMESPACE deployment/notes-app 2>/dev/null || true   # only matters if a rollout was paused
kubectl rollout undo -n $NAMESPACE deployment/notes-app
kubectl rollout status -n $NAMESPACE deployment/notes-app --timeout=60s
```
* schema_version still 1 (migration never ran / was killed before the last UPDATE): the undo is safe and v1 pods go Ready.
* schema_version = 2 (migration completed): `rollout undo` changes the Deployment but NOT the database. `body` no longer exists, so v1 pods fail their readiness probe (`Unknown column 'body'`) and the rows with id>10 have lost their text for good. Undo cannot help: go to section 6.
* The reverse also bites: v2 pods refuse to be Ready while schema_version = 1, so after a restore never "roll forward" to v2 until migrate-v2 has run again.

## 6. Restore from backup
```bash
kubectl scale -n $NAMESPACE deployment/notes-app --replicas=0
until [ -z "$(kubectl get pods -n $NAMESPACE -l app=notes-app -o name)" ]; do sleep 2; done      # no writers left
export DUMP_FILE=notesdb-$BACKUP_TS.sql                       # the pre-upgrade dump (check: kubectl exec -n $NAMESPACE backup-reader -- ls -l /backup)
export TS=$(date +%Y%m%d-%H%M%S)
render manifests/70-restore-job.yaml | kubectl apply -f -
kubectl wait -n $NAMESPACE --for=condition=complete job/restore-$STUDENT_ID-$TS --timeout=180s
kubectl logs -n $NAMESPACE job/restore-$STUDENT_ID-$TS        # shows counts + schema_version reset to 1
kubectl set image -n $NAMESPACE deployment/notes-app app=$DOCKERHUB_USER/$IMAGE_REPO:v1
kubectl scale -n $NAMESPACE deployment/notes-app --replicas=2
kubectl rollout status -n $NAMESPACE deployment/notes-app --timeout=120s
./rowcount.sh                                                 # must equal the step-3 numbers exactly
curl -s localhost:$APP_PORT | head -3
kubectl rollout history -n $NAMESPACE deployment/notes-app
```
If a Deployment rollout was interrupted/paused first: `kubectl rollout resume` is NOT needed here, scaling to 0 and `set image` replace the whole rollout.

## 7. Rollback or restore? (decide BEFORE touching anything, then confirm with ./rowcount.sh)

| Situation | What `./rowcount.sh` shows | `rollout undo` alone safe? | Correct action |
|---|---|---|---|
| Migration Job not run yet (or failed at once) | schema 1, `body` intact | Yes - no data changed | rollout undo (or nothing) |
| Job killed mid-copy (twist b) | schema **1**, but `content` column exists AND `body` still exists (DDL auto-committed, no rollback) | Serving: yes (body intact, v1 works). Clean state: no - re-running migrate-v2 fails with "Duplicate column name 'content'" | restore from backup (or drop the half-made column) so migration can be re-run cleanly; undo the image if v2 was set |
| Job completed (twist a), v2 rolling out | schema **2**, `body` gone, rows > 10 have NULL content | **No** - schema/data changes are not reverted | restore from backup, then v1 image |
| Job completed, Deployment rollout interrupted (twist c) | schema 2, mix of v1 (NotReady) and v2 pods | **No** - same damage as above | restore from backup, then v1 image |
