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

echo "[entrypoint] ensuring test database '${POSTGRES_TEST_DB}' exists"
export PGPASSWORD="${POSTGRES_PASSWORD}"
exists=$(psql -h "${POSTGRES_HOST}" -p "${POSTGRES_PORT}" -U "${POSTGRES_USER}" -d postgres -tAc \
    "SELECT 1 FROM pg_database WHERE datname='${POSTGRES_TEST_DB}'")
if [ "${exists}" != "1" ]; then
    psql -h "${POSTGRES_HOST}" -p "${POSTGRES_PORT}" -U "${POSTGRES_USER}" -d postgres \
        -c "CREATE DATABASE ${POSTGRES_TEST_DB}"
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
if [ -n "${MIGRATION_VERSION:-}" ]; then
    echo "[entrypoint] MIGRATION_VERSION=${MIGRATION_VERSION}, using 'goto'"
    migrate -path /app/migrations -database "${MAIN_DB_URL}" goto "${MIGRATION_VERSION}"
else
    echo "[entrypoint] MIGRATION_VERSION not set, applying all migrations"
    migrate -path /app/migrations -database "${MAIN_DB_URL}" up
fi

echo "[entrypoint] done."
