## Запросы

- **OLTP read** 
`GET /api/accounts/{id}/overview` - `SELECT` с JOIN на 4 таблицы - просмотр полных данных об аккаунте абонента
- **OLTP write** 
`POST /api/payments` - INSERT
`PATCH /api/subscriptions/{id}/status` - UPDATE статуса подписки и запись в историю операций
- **OLAP** 
`GET /api/reports/revenue` - SUM/GROUP BY day - выручка в определенный диапазон дат
После оптимизации - создание *materialized view* по ежедневной выручке, читаем из неё
`GET /api/reports/top-services` - RANK() OVER на таблицу тарификации + LEFT JOIN на usage_event_tags
- **Log / time-series** 
`POST /api/usage` - INSERT в usage_events, каждое событие тарификации сохраняется тут, часто пишем, редко читаем

## Запуск нагрузки

Формирование explain файлов
```sh
docker compose --profile explain run --rm explain 1
```

```sh
docker compose --profile loadtest run --rm -e PROFILE=1 k6 run /load/k6_script.js
```

Формирование csv таблиц по запросам в БД
```sh
docker compose exec patroni2 psql -h haproxy -p 5432 -U billing -d billing -tAc "
COPY (SELECT query, mean_exec_time, calls, shared_blks_hit, shared_blks_read
      FROM pg_stat_statements ORDER BY mean_exec_time DESC LIMIT 50)
TO STDOUT WITH CSV HEADER" > profiling/1/pg_stat_statements.csv
```

## Наблюдаемая деградация

Миграция 11 и добавление JOIN тэга на сервисы

| Миграция | Добавлено | Что меняется |
|---|---|---|
| 011 | `ALTER TABLE usage_events ADD notes TEXT` | nullable заметка к событиям CDR |
| 011 | `CREATE TABLE usage_event_tags (id, usage_event_id FK, tag)` | таблица с тэгами которю JOIN на самую горячую таблицу - usage_events |
| - | `LEFT JOIN usage_event_tags` добавили к top-services | усложнение запроса |

Установил `SEED_COUNT=10000`, т.к. при больших значениях падает seeder на этапе инициализации, 

#### Изменение метрики p95 запросов между конфигурациями 1 и 2

| Endpoint | было | стало | Δ | гипотеза по EXPLAIN |
|---|---|---|---|---|
| `report_top_services` | 308 | 1491 | +383% | Sequence Scan по огромной таблице `usage_events` + Hash Join всей `usage_event_tags`, стоит добавить индекс на FK к таблице тегов |
| `account_overview` | 245 | 354 | +44% | Скорее всего время выросло только по причине загруженности CPU запросом выше, т.к. в EXPLAIN цена запроса не изменилась |


## Пункт 3 - оптимизация

| Запрос | Проблема| Предлагаемое решение | Ожидаемый эффект |
|---|---|---|---|
| `/reports/top-services`, OLAP | Parallel Sequence Scan по самой большой таблицу `usage_events`, фильтр `started_at BETWEEN` без индекса | Добавляем B-tree индекс `usage_events.started_at`, чтобы ускорить фильтрацию по датам | Index Range Scan вместо полного прохода по таблице |
| `/reports/top-services`, OLAP | Hash Left Join всех `usage_event_tags` поверх таблицы `usage_events` | Добавляем B-tree индекс `usage_event_tags.usage_event_id` | Nested Loop Index Scan по нужным Id |
| `/reports/revenue`, OLAP | Полная агрегация таблицы `invoices` при каждом вызове | *MATERIALIZED VIEW* `mv_daily_revenue` - выручка на каждый день, читаем из новой таблицы | Падение нагрузки на основную таблицу |

### Write-only прогон

```sh
docker compose --profile loadtest run --rm -e PROFILE=3 k6 run /load/k6_writes_only.js
```

Результаты - падение производительности на операции вставки и обновления, из-за 


### Полный смешанный прогон

```sh
docker compose --profile loadtest run --rm -e PROFILE=3 k6 run /load/k6_script.js
```

## Итоговая сводная

| Запрос | p95 (1) | p95 (2) | p95 (3) | Δ (1 -> 2) | Δ (2 -> 3) | Изменения |
|---|---|---|---|---|---|---|
| `GET /reports/revenue` | 348.57 | 405.41 | 288.46 | +16% | −29% | Material View `mv_daily_revenue` |
| `GET /reports/top-services` | 308.57 | 1491.43 | 1254.81 | +383% | −16% | idx `usage_events(started_at)` + idx `usage_event_tags(usage_event_id)` |
| `POST /usage` | 329.49 | 243.85 | 310.10 | −26% | +27% | проверка регрессии записи |

### Замечание

Material View поднял производительность сложного запроса с ежедневной выручкой, но вот индексы - не сильно помогли, в пределах флуктуации, в EXPLAIN видно, что БД их не использует, странно, хотя общее выполнения по анализатору упало