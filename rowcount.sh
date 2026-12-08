#!/usr/bin/env bash
# THE row-count proof one-liner:  ./rowcount.sh
# Prints total rows, non-NULL text column (body in v1, content in v2) and schema_version.
cd "$(dirname "$0")" && source ./lib.sh
kubectl -n "$NAMESPACE" exec -i deploy/mysql -- bash -s <<'EOF'
export MYSQL_PWD="$MYSQL_ROOT_PASSWORD"
COL=$(mysql -uroot -N -B notesdb -e "SELECT COLUMN_NAME FROM information_schema.COLUMNS WHERE TABLE_SCHEMA='notesdb' AND TABLE_NAME='notes' AND COLUMN_NAME IN ('body','content') LIMIT 1")
mysql -uroot notesdb -e "SELECT COUNT(*) AS total_rows, COUNT($COL) AS non_null_$COL, (SELECT MAX(version) FROM schema_version) AS schema_version FROM notes"
EOF
