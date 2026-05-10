#!/bin/sh
set -eu

: "${POSTGRES_HOST:?}"
: "${POSTGRES_PORT:?}"
: "${POSTGRES_DB:?}"
: "${POSTGRES_USER:?}"
: "${PGPASSWORD:?}"
: "${MINIO_HOST:?}"
: "${MINIO_PORT:?}"
: "${BACKUP_USER:?}"
: "${BACKUP_PASSWORD:?}"
: "${BUCKET_BACKUP_NAME:?}"
: "${BACKUP_RETENTION_COUNT:?}"

TIMESTAMP=$(date -u +%Y%m%dT%H%M%SZ)
FILE="${POSTGRES_DB}-${TIMESTAMP}.dump"
TMPFILE="/tmp/${FILE}"

echo "[backup ${TIMESTAMP}] dumping ${POSTGRES_DB} from ${POSTGRES_HOST}"
pg_dump \
    -h "${POSTGRES_HOST}" \
    -p "${POSTGRES_PORT}" \
    -U "${POSTGRES_USER}" \
    -d "${POSTGRES_DB}" \
    --format=custom \
    --no-owner \
    --no-acl \
    --compress=9 \
    --file="${TMPFILE}"

SIZE=$(stat -c '%s' "${TMPFILE}")
echo "[backup ${TIMESTAMP}] dump ready: ${FILE} (${SIZE} bytes)"

mc alias set backup "http://${MINIO_HOST}:${MINIO_PORT}" "${BACKUP_USER}" "${BACKUP_PASSWORD}" >/dev/null

mc cp --quiet "${TMPFILE}" "backup/${BUCKET_BACKUP_NAME}/${FILE}"
echo "[backup ${TIMESTAMP}] uploaded to ${BUCKET_BACKUP_NAME}/${FILE}"
rm -f "${TMPFILE}"

TOTAL=$(mc ls "backup/${BUCKET_BACKUP_NAME}/" | wc -l)
EXTRA=$((TOTAL - BACKUP_RETENTION_COUNT))
if [ "${EXTRA}" -gt 0 ]; then
    echo "[backup ${TIMESTAMP}] pruning ${EXTRA} old backup(s), keeping last ${BACKUP_RETENTION_COUNT}"
    mc ls "backup/${BUCKET_BACKUP_NAME}/" | sort | head -n "${EXTRA}" | awk '{print $NF}' | while read -r OLD; do
        [ -n "${OLD}" ] || continue
        echo "[backup ${TIMESTAMP}] rm ${OLD}"
        mc rm "backup/${BUCKET_BACKUP_NAME}/${OLD}"
    done
fi

echo "[backup ${TIMESTAMP}] done"
