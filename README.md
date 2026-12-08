# Project 7 - Zero-data-loss app upgrade (CLO835)

Student ID: set once in `params.env` (`STUDENT_ID`). Namespace = `upgrade-<STUDENT_ID>`.

A small Flask notes app (v1, v2) on MySQL 8.0. Every version change runs a schema-migration Job before the new pods roll out.
v2 ships a deliberately broken migration (`migrations/002_v2.sql`) that corrupts data in a way `kubectl rollout undo` cannot repair;
the fix is a restore from a `mysqldump` backup taken before the upgrade.

## Quick start (clean host with Docker, kind, kubectl, curl)
```bash
git clone https://github.com/muskanbhambu27/clo835-project.git && cd clo835-project
# identity settings (STUDENT_ID, DOCKERHUB_USER, IMAGE_REPO) are already set in params.env - the one place to change them
./bootstrap.sh
```
Then follow `runbook.md`.

## Layout
| Path | Purpose |
|---|---|
| `params.env`, `lib.sh` | single source of student ID / Docker Hub user / storage class; `render()` fills `{{PLACEHOLDERS}}` |
| `kind-config.yaml` | 1 control-plane + 1 worker (label `workload=app`), host port 30080 -> NodePort 30080 |
| `manifests/` | numbered raw YAML (00 namespace ... 70 restore job). No Helm, no kustomize |
| `app/v1`, `app/v2` | Flask source + Dockerfile for each version (images: `<DOCKERHUB_USER>/<IMAGE_REPO>:v1`, `:v2`, i.e. `mmuskan24/clo835-project:v1` and `:v2`) |
| `migrations/` | `001_init.sql`, `002_v2.sql` (broken by design, committed as-is) |
| `seed/seed.sql` | 20 rows authored by the student ID |
| `bootstrap.sh`, `rowcount.sh` | cluster + system bring-up; row-count proof one-liner |
| `runbook.md` | tested, copy-paste procedures for the live demo |
| `evidence/` | pre-submission dry-run terminal logs |
| `docs/architecture.svg` | architecture diagram |

## Secrets
`bootstrap.sh` creates `mysql-creds-<STUDENT_ID>` with random passwords at run time. No password is stored in git.
CI (`.github/workflows/build-push.yml`) only builds and pushes images, using GitHub Actions secrets `DOCKERHUB_USERNAME` / `DOCKERHUB_TOKEN`.

## Running on the kubeadm cluster on AWS
```bash
kubectl label node <worker-node-name> workload=app      # once
SKIP_KIND=1 STORAGE_CLASS=local-path ./bootstrap.sh
```
