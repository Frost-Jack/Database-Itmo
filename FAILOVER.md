## Репликация БД

- `etcd1`, `etcd2`, `etcd3` - DCS кворум, для определения мастера в реплике
- `patroni1`, `patroni2` - PostgreSQL под управлением Patroni. Один primary, один streaming, кто первый получит от DCS ключ, словит лок на лидера
- `haproxy` - единая точка входа. На `:5432` пускает только текущего primary, еа `:5433` - реплики


## Состояние кластера

```
docker compose exec patroni1 patronictl -c /tmp/patroni.yml list
```

## Команды

- Принудительный failover:
  ```
  docker compose exec patroni1 patronictl -c /tmp/patroni.yml switchover
  ```
- Содержимое DCS
  ```
  docker compose exec etcd1 etcdctl get --prefix /db/
  ```
- Прямой коннект к ноде, без HAPROXY
  ```
  docker compose exec patroni1 psql -U billing -d billing
  ```
