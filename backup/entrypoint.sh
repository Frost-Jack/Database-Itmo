#!/bin/sh
set -eu

: "${BACKUP_INTERVAL:?}"

echo "[entrypoint] running initial backup"
if ! /usr/local/bin/backup.sh; then
    echo "[entrypoint] initial backup failed, schedule will retry"
fi

echo "[entrypoint] scheduling: '${BACKUP_INTERVAL}'"
echo "${BACKUP_INTERVAL} /usr/local/bin/backup.sh" > /etc/crontab

exec /usr/local/bin/supercronic -passthrough-logs /etc/crontab
