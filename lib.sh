#!/usr/bin/env bash
# Sourced by bootstrap.sh, rowcount.sh and the runbook:  source ./lib.sh
# (no "set -e" here on purpose: it is also sourced into your interactive shell)
_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
set -a; . "$_LIB_DIR/params.env"; set +a
export NAMESPACE="upgrade-${STUDENT_ID}"
export REPO_ROOT="$_LIB_DIR"

# render FILE... : fill the {{PLACEHOLDERS}} (STUDENT_ID, NAMESPACE, DOCKERHUB_USER, IMAGE_REPO, STORAGE_CLASS) from params.env (+ TS, TARGET, DUMP_FILE if set)
render() {
  sed -e "s|{{STUDENT_ID}}|${STUDENT_ID}|g" \
      -e "s|{{NAMESPACE}}|${NAMESPACE}|g" \
      -e "s|{{DOCKERHUB_USER}}|${DOCKERHUB_USER}|g" \
      -e "s|{{IMAGE_REPO}}|${IMAGE_REPO}|g" \
      -e "s|{{STORAGE_CLASS}}|${STORAGE_CLASS}|g" \
      -e "s|{{TS}}|${TS:-}|g" \
      -e "s|{{TARGET}}|${TARGET:-}|g" \
      -e "s|{{DUMP_FILE}}|${DUMP_FILE:-}|g" "$@"
}
# k ARGS... : kubectl inside our namespace
k() { kubectl -n "$NAMESPACE" "$@"; }
