#!/usr/bin/env bash
set -euo pipefail

: "${POSTGRES_HOST:?}"
: "${POSTGRES_PORT:?}"
: "${POSTGRES_DB:?}"
: "${POSTGRES_USER:?}"
: "${POSTGRES_PASSWORD:?}"
: "${POSTGRES_TEST_DB:?}"

MAIN_DB_URL="postgres://${POSTGRES_USER}:${POSTGRES_PASSWORD}@${POSTGRES_HOST}:${POSTGRES_PORT}/${POSTGRES_DB}?sslmode=disable"
TEST_DB_URL="postgres://${POSTGRES_USER}:${POSTGRES_PASSWORD}@${POSTGRES_HOST}:${POSTGRES_PORT}/${POSTGRES_TEST_DB}?sslmode=disable"

echo "[entrypoint] waiting for postgres at ${POSTGRES_HOST}:${POSTGRES_PORT}"
until pg_isready -h "${POSTGRES_HOST}" -p "${POSTGRES_PORT}" -U "${POSTGRES_USER}" >/dev/null 2>&1; do
    sleep 1
done

export PGPASSWORD="${POSTGRES_PASSWORD}"
echo "[entrypoint] waiting for writable primary"
tries=0
until [ "$(psql -h "${POSTGRES_HOST}" -p "${POSTGRES_PORT}" -U "${POSTGRES_USER}" -d postgres \
        -tAc 'SELECT pg_is_in_recovery()' 2>/dev/null)" = "f" ]; do
    tries=$((tries + 1))
    if [ "${tries}" -gt 60 ]; then
        echo "[entrypoint] timeout: no writable primary behind ${POSTGRES_HOST}:${POSTGRES_PORT}"
        exit 1
    fi
    sleep 1
done

echo "[entrypoint] ensuring test database '${POSTGRES_TEST_DB}' exists"
exists=$(psql -h "${POSTGRES_HOST}" -p "${POSTGRES_PORT}" -U "${POSTGRES_USER}" -d postgres -tAc \
    "SELECT 1 FROM pg_database WHERE datname='${POSTGRES_TEST_DB}'")
if [ "${exists}" != "1" ]; then
    psql -h "${POSTGRES_HOST}" -p "${POSTGRES_PORT}" -U "${POSTGRES_USER}" -d postgres \
        -c "CREATE DATABASE ${POSTGRES_TEST_DB}"
fi

if [ -n "${MONITORING_USER:-}" ] && [ -n "${MONITORING_PASSWORD:-}" ]; then
    echo "[entrypoint] ensuring monitoring role '${MONITORING_USER}' exists"
    psql -h "${POSTGRES_HOST}" -p "${POSTGRES_PORT}" -U "${POSTGRES_USER}" -d "${POSTGRES_DB}" \
        -v ON_ERROR_STOP=1 <<SQL
DO \$\$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = '${MONITORING_USER}') THEN
        CREATE ROLE ${MONITORING_USER} LOGIN PASSWORD '${MONITORING_PASSWORD}';
    ELSE
        ALTER ROLE ${MONITORING_USER} WITH LOGIN PASSWORD '${MONITORING_PASSWORD}';
    END IF;
END
\$\$;

GRANT pg_monitor TO ${MONITORING_USER};
GRANT CONNECT ON DATABASE ${POSTGRES_DB} TO ${MONITORING_USER};
GRANT USAGE ON SCHEMA public TO ${MONITORING_USER};
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON TABLES TO ${MONITORING_USER};
SQL
fi

export MIGRATE_DATABASE_URL="${TEST_DB_URL}"

echo "[entrypoint] resetting test DB to a clean state"
migrate -path /app/migrations -database "${TEST_DB_URL}" drop -f

echo "[entrypoint] running Seqwall staircase on '${POSTGRES_TEST_DB}'"
seqwall staircase \
    --postgres-url "${TEST_DB_URL}" \
    --migrations-path /app/migrations \
    --migrations-extension .up.sql \
    --upgrade "bash /app/scripts/ci-up-one.sh {current_migration}" \
    --downgrade "bash /app/scripts/ci-down-one.sh {current_migration}"

echo "[entrypoint] staircase passed, applying migrations to '${POSTGRES_DB}'"

dirty_version=$(psql -h "${POSTGRES_HOST}" -p "${POSTGRES_PORT}" -U "${POSTGRES_USER}" -d "${POSTGRES_DB}" -tAc \
    "SELECT version FROM schema_migrations WHERE dirty = true LIMIT 1" 2>/dev/null || true)
if [ -n "${dirty_version:-}" ]; then
    prev=$((dirty_version - 1))
    echo "[entrypoint] WARNING: schema_migrations is dirty at version ${dirty_version}, forcing back to ${prev}"
    migrate -path /app/migrations -database "${MAIN_DB_URL}" force "${prev}"
fi

if [ -n "${MIGRATION_VERSION:-}" ]; then
    echo "[entrypoint] MIGRATION_VERSION=${MIGRATION_VERSION}, using 'goto'"
    migrate -path /app/migrations -database "${MAIN_DB_URL}" goto "${MIGRATION_VERSION}"
else
    echo "[entrypoint] MIGRATION_VERSION not set, applying all migrations"
    migrate -path /app/migrations -database "${MAIN_DB_URL}" up
fi

echo "[entrypoint] ensuring pg_stat_statements extension"
psql -h "${POSTGRES_HOST}" -p "${POSTGRES_PORT}" -U "${POSTGRES_USER}" -d "${POSTGRES_DB}" \
    -v ON_ERROR_STOP=1 -c "CREATE EXTENSION IF NOT EXISTS pg_stat_statements;"

echo "[entrypoint] done."
