#!/bin/sh
set -eu

DB_NAME="${POSTGRES_DB:-billing}"
DB_USER="${POSTGRES_USER:-billing}"
echo "[post_bootstrap] ensuring database '${DB_NAME}' exists (as ${DB_USER})"

psql -U "${DB_USER}" -d postgres -v ON_ERROR_STOP=1 <<SQL
SELECT 'CREATE DATABASE ${DB_NAME}'
WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = '${DB_NAME}')\gexec
SQL

echo "[post_bootstrap] done"
