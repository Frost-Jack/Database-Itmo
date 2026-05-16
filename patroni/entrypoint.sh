#!/bin/sh
set -eu

: "${PATRONI_NAME:?}"
: "${PATRONI_SCOPE:?}"
: "${PATRONI_ETCD3_HOSTS:?}"
: "${REPLICATION_USER:?}"
: "${REPLICATION_PASSWORD:?}"
: "${POSTGRES_USER:?}"
: "${POSTGRES_PASSWORD:?}"
: "${POSTGRES_DB:?}"

mkdir -p /var/lib/postgresql/data/pgdata
chmod 700 /var/lib/postgresql/data/pgdata

envsubst < /etc/patroni/patroni.yml.template > /tmp/patroni.yml

export POSTGRES_DB

exec patroni /tmp/patroni.yml
