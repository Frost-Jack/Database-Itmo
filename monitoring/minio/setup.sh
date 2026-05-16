#!/bin/sh
set -eu

: "${MINIO_HOST:?}"
: "${MINIO_PORT:?}"
: "${MINIO_ROOT_USER:?}"
: "${MINIO_ROOT_PASSWORD:?}"
: "${BACKUP_USER:?}"
: "${BACKUP_PASSWORD:?}"
: "${BUCKET_BACKUP_NAME:?}"

echo "[minio-setup] configuring alias"
mc alias set local "http://${MINIO_HOST}:${MINIO_PORT}" "${MINIO_ROOT_USER}" "${MINIO_ROOT_PASSWORD}"

echo "[minio-setup] ensuring bucket '${BUCKET_BACKUP_NAME}' exists"
mc mb --ignore-existing "local/${BUCKET_BACKUP_NAME}"

echo "[minio-setup] writing policy for bucket '${BUCKET_BACKUP_NAME}'"
# Р С›Р В±РЎР‚Р В°Р В· minio/mc Р СР С‘Р Р…Р С‘Р СР В°Р В»РЎРЉР Р…РЎвЂ№Р в„–, Р В±Р ВµР В· sed/awk, РЎРѓ Р Р…Р С‘Р С minio Р Р…Р Вµ Р С—Р С•Р Т‘Р Р…Р С‘Р СР В°Р В»РЎРѓРЎРЏ
cat > /tmp/backup-policy.json <<EOF
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Sid": "ListBucket",
            "Effect": "Allow",
            "Action": ["s3:ListBucket"],
            "Resource": ["arn:aws:s3:::${BUCKET_BACKUP_NAME}"]
        },
        {
            "Sid": "ReadWriteBackups",
            "Effect": "Allow",
            "Action": ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"],
            "Resource": ["arn:aws:s3:::${BUCKET_BACKUP_NAME}/*"]
        }
    ]
}
EOF

POLICY_NAME="billing-backup-policy"
if ! mc admin policy create local "${POLICY_NAME}" /tmp/backup-policy.json 2>/dev/null; then
    mc admin policy add local "${POLICY_NAME}" /tmp/backup-policy.json
fi

echo "[minio-setup] ensuring user '${BACKUP_USER}' exists"
if ! mc admin user info local "${BACKUP_USER}" >/dev/null 2>&1; then
    mc admin user add local "${BACKUP_USER}" "${BACKUP_PASSWORD}"
else
    mc admin user add local "${BACKUP_USER}" "${BACKUP_PASSWORD}"
fi

echo "[minio-setup] attaching policy to user"
mc admin policy attach local "${POLICY_NAME}" --user "${BACKUP_USER}" 2>/dev/null \
    || mc admin policy set local "${POLICY_NAME}" user="${BACKUP_USER}" 2>/dev/null \
    || true

echo "[minio-setup] done"
