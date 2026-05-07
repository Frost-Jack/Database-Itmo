#!/usr/bin/env bash
set -euo pipefail

: "${MIGRATE_DATABASE_URL:?MIGRATE_DATABASE_URL must be set}"
file="${1:?migration file path is required}"

echo "[ci-down-one] rolling back: $(basename "$file")"
migrate -path /app/migrations -database "${MIGRATE_DATABASE_URL}" down 1
