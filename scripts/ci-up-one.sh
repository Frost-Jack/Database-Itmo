#!/usr/bin/env bash
set -euo pipefail

: "${MIGRATE_DATABASE_URL:?MIGRATE_DATABASE_URL must be set}"
file="${1:?migration file path is required}"

base=$(basename "$file")
version="${base%%_*}"
version=$((10#$version))

migrate -path /app/migrations -database "${MIGRATE_DATABASE_URL}" goto "$version"
