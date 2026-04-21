#!/usr/bin/env bash
# restore.sh — restore a pg_dump backup into the running stack.
#
# Usage:
#     ./scripts/restore.sh ./backups/perspectiv-20260421-023000.dump
#
# WARNING: this DROPs and RECREATEs the target database. Take a fresh
# backup before running against a live deployment.

set -euo pipefail

if [[ $# -ne 1 ]]; then
    echo "usage: $0 <path-to-dump>" >&2
    exit 2
fi

DUMP="$1"
if [[ ! -f "${DUMP}" ]]; then
    echo "error: dump file not found: ${DUMP}" >&2
    exit 1
fi

DB="${POSTGRES_DB:-perspectiv}"
USER="${POSTGRES_USER:-perspectiv_user}"

echo "About to DROP database '${DB}' and restore from ${DUMP}."
read -r -p "Type 'RESTORE' to confirm: " confirm
[[ "${confirm}" == "RESTORE" ]] || { echo "aborted."; exit 1; }

# Stop the app so there are no live connections.
docker compose stop perspectiv

# Drop and recreate the target database (connect to 'postgres' system db).
docker compose exec -T postgres psql -U "${USER}" -d postgres -c \
    "DROP DATABASE IF EXISTS \"${DB}\";"
docker compose exec -T postgres psql -U "${USER}" -d postgres -c \
    "CREATE DATABASE \"${DB}\";"

# Restore.
docker compose exec -T postgres pg_restore \
    -U "${USER}" -d "${DB}" \
    --no-owner --no-acl \
    < "${DUMP}"

# Start the app back up.
docker compose start perspectiv

echo "[OK] Restore complete. App is back online."
