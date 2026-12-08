#!/usr/bin/env bash
# Brings the whole project up from a clean clone. Needs: docker, kind, kubectl (+ curl).
#   kind (default):        ./bootstrap.sh
#   kubeadm cluster / AWS: SKIP_KIND=1 STORAGE_CLASS=local-path ./bootstrap.sh
set -euo pipefail
cd "$(dirname "$0")"
source ./lib.sh
START=$(date +%s)
log()  { printf '\n==> %s\n' "$*"; }
need() { command -v "$1" >/dev/null 2>&1 || { echo "missing tool: $1" >&2; exit 1; }; }
apply() { render "$1" | kubectl apply -f -; }

need kubectl; need curl
[ "$SKIP_KIND" = "1" ] || { need docker; need kind; }
[ "$DOCKERHUB_USER" != "CHANGE_ME" ] || { echo "Edit DOCKERHUB_USER in params.env first" >&2; exit 1; }

log "1/9 cluster"
if [ "$SKIP_KIND" != "1" ]; then
  if kind get clusters 2>/dev/null | grep -qx "$CLUSTER_NAME"; then
    echo "kind cluster $CLUSTER_NAME already exists"
  else
    kind create cluster --name "$CLUSTER_NAME" --config kind-config.yaml --wait 180s
  fi
  kubectl config use-context "kind-$CLUSTER_NAME" >/dev/null
fi
kubectl get nodes --no-headers -l workload=app | grep -q . || {
  echo "No node has label workload=app. On kubeadm run: kubectl label node <worker-name> workload=app" >&2; exit 1; }

log "2/9 namespace $NAMESPACE"
apply manifests/00-namespace.yaml

log "3/9 secret mysql-creds-$STUDENT_ID (random passwords, never stored in git)"
if ! k get secret "mysql-creds-$STUDENT_ID" >/dev/null 2>&1; then
  rand() { head -c 48 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 20 || true; }
  k create secret generic "mysql-creds-$STUDENT_ID" \
    --from-literal=MYSQL_ROOT_PASSWORD="$(rand)" \
    --from-literal=MYSQL_USER=app \
    --from-literal=MYSQL_PASSWORD="$(rand)"
else
  echo "secret already exists, keeping it"
fi

log "4/9 config, migrations ConfigMap, seed ConfigMap, storage"
apply manifests/10-config.yaml
k create configmap migrations --from-file=migrations/ --dry-run=client -o yaml | kubectl apply -f -
TMP=$(mktemp -d); render seed/seed.sql > "$TMP/seed.sql"
k create configmap seed-sql --from-file=seed.sql="$TMP/seed.sql" --dry-run=client -o yaml | kubectl apply -f -
apply manifests/20-storage.yaml

log "5/9 MySQL"
apply manifests/30-mysql.yaml
k rollout status deployment/mysql --timeout=300s

run_job() {   # run_job <template> <job-name>
  k delete job "$2" --ignore-not-found >/dev/null
  render "$1" | kubectl apply -f -
  if ! k wait --for=condition=complete "job/$2" --timeout=300s; then
    echo "JOB $2 FAILED - logs:" >&2; k logs "job/$2" >&2 || true; exit 1
  fi
  k logs "job/$2"
}

log "6/9 migrate-v1"
TARGET=1 run_job manifests/40-migrate-job.yaml migrate-v1

log "7/9 seed rows for $STUDENT_ID"
run_job manifests/45-seed-job.yaml "seed-$STUDENT_ID"

log "8/9 app v1 + backup-reader helper pod"
apply manifests/50-app.yaml
apply manifests/61-backup-reader.yaml
k rollout status deployment/notes-app --timeout=300s
k wait --for=condition=Ready pod/backup-reader --timeout=120s

log "9/9 wait for v1 to answer on http://localhost:${APP_PORT}"
ok=0
for _ in $(seq 1 90); do
  if curl -fsS "http://localhost:${APP_PORT}/" 2>/dev/null | grep -q "Served by ${STUDENT_ID} - app v1 - schema v1"; then ok=1; break; fi
  sleep 2
done
[ "$ok" = "1" ] || { echo "app did not answer on the NodePort" >&2; exit 1; }
curl -s "http://localhost:${APP_PORT}/" | head -2
./rowcount.sh
echo; echo "DONE in $(( $(date +%s) - START ))s"
