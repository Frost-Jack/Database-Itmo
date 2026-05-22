## Доступ к консоли MiniO

`http://localhost:9001` - посмотреть бакеты

Или из консоли:
```
docker compose exec backup mc ls backup/${BUCKET_BACKUP_NAME}/
```

## Восстановить бэкап

Скачиваем дамп и копируем в tmp директорию
```
docker compose exec backup mc cp backup/billing-backups/billing-20260522T140000Z.dump /tmp/r.dump
docker compose cp backup:/tmp/r.dump ./r.dump
```

Сносим стоящую БД и восстанавливаем из дампа
```
docker compose exec postgres psql -U billing -d postgres -c "DROP DATABASE billing;"
docker compose exec postgres psql -U billing -d postgres -c "CREATE DATABASE billing;"
```

```
docker compose cp ./r.dump postgres:/tmp/r.dump
docker compose exec postgres pg_restore -U billing -d billing --no-owner --no-acl /tmp/r.dump
```

Или восстановление в отдельную базу `billing_restore`:
```
docker compose exec postgres psql -U billing -d postgres -c "CREATE DATABASE billing_restore;"
docker compose exec postgres pg_restore -U billing -d billing_restore --no-owner --no-acl /tmp/r.dump
```

## Ручной бэкап

```
docker compose exec backup /usr/local/bin/backup.sh
```

## Ручное восстановление

```
docker compose cp ./backup/file.dump backup:/tmp/r.dump
```