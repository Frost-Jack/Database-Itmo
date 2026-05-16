#!/bin/sh
set -eu

PROFILE="${1:-1}"
OUT_DIR="/profiling/${PROFILE}/explain"
mkdir -p "${OUT_DIR}"

: "${POSTGRES_HOST:?}"
: "${POSTGRES_PORT:?}"
: "${POSTGRES_DB:?}"
: "${POSTGRES_USER:?}"
: "${PGPASSWORD:?}"

PSQL="psql -h ${POSTGRES_HOST} -p ${POSTGRES_PORT} -U ${POSTGRES_USER} -d ${POSTGRES_DB} -v ON_ERROR_STOP=1 -X"

run() {
    name="$1"
    sql="$2"
    echo "[explain] ${name}"
    ${PSQL} -c "${sql}" > "${OUT_DIR}/${name}.txt"
}

fetch_id() {
    ${PSQL} -tAc "SELECT id FROM $1 ORDER BY id LIMIT 1" | tr -d '[:space:]'
}

ACCOUNT_ID="$(fetch_id accounts)"
SUBSCRIPTION_ID="$(fetch_id subscriptions)"
SERVICE_ID="$(fetch_id services)"

if [ -z "${ACCOUNT_ID}" ] || [ -z "${SUBSCRIPTION_ID}" ] || [ -z "${SERVICE_ID}" ]; then
    echo "[explain] seed data not found (accounts/subscriptions/services Р С—РЎС“РЎРѓРЎвЂљРЎвЂ№)" >&2
    exit 1
fi
echo "[explain] using account_id=${ACCOUNT_ID} subscription_id=${SUBSCRIPTION_ID} service_id=${SERVICE_ID}"

DATE_FROM="(now() - interval '365 days')"
DATE_TO="now()"

run account_overview "EXPLAIN (ANALYZE, BUFFERS)
SELECT a.id, a.balance, a.status,
       c.display_name, c.client_group,
       s.id AS subscription_id, s.status AS subscription_status,
       tp.name AS tariff_name, tp.monthly_fee
FROM accounts a
JOIN customers c ON c.id = a.customer_id
LEFT JOIN subscriptions s ON s.account_id = a.id AND s.status = 'active'
LEFT JOIN tariff_plans tp ON tp.id = s.tariff_plan_id
WHERE a.id = ${ACCOUNT_ID};"

run payment_create "BEGIN;
EXPLAIN (ANALYZE, BUFFERS)
INSERT INTO payments (account_id, amount, status, paid_at)
VALUES (${ACCOUNT_ID}, 123.45, 'succeeded', now());
ROLLBACK;"

run subscription_status_update "BEGIN;
EXPLAIN (ANALYZE, BUFFERS)
UPDATE subscriptions SET status = 'active' WHERE id = ${SUBSCRIPTION_ID};
ROLLBACK;"

run report_revenue "EXPLAIN (ANALYZE, BUFFERS)
SELECT date_trunc('day', issued_at)::date AS day,
       SUM(total_amount) AS total_revenue,
       COUNT(*) AS invoice_count
FROM invoices
WHERE issued_at BETWEEN ${DATE_FROM} AND ${DATE_TO}
GROUP BY 1
ORDER BY 1;"

if ${PSQL} -tAc "SELECT to_regclass('mv_daily_revenue') IS NOT NULL" | grep -q t; then
    run report_revenue_matview "EXPLAIN (ANALYZE, BUFFERS)
SELECT day, total_revenue, invoice_count
FROM mv_daily_revenue
WHERE day BETWEEN (${DATE_FROM})::date AND (${DATE_TO})::date
ORDER BY day;"
fi

if ${PSQL} -tAc "SELECT to_regclass('usage_event_tags') IS NOT NULL" | grep -q t; then
    run report_top_services "EXPLAIN (ANALYZE, BUFFERS)
WITH per_service AS (
    SELECT s.name AS service_name,
           COALESCE(t.tag, '(no-tag)') AS tag,
           SUM(u.quantity) AS quantity
    FROM usage_events u
    JOIN services s ON s.id = u.service_id
    LEFT JOIN usage_event_tags t ON t.usage_event_id = u.id
    WHERE u.started_at BETWEEN ${DATE_FROM} AND ${DATE_TO}
    GROUP BY s.name, COALESCE(t.tag, '(no-tag)')
)
SELECT service_name, tag, quantity,
       RANK() OVER (ORDER BY quantity DESC) AS rank
FROM per_service
ORDER BY quantity DESC
LIMIT 10;"
else
    run report_top_services "EXPLAIN (ANALYZE, BUFFERS)
WITH per_service AS (
    SELECT s.name AS service_name,
           SUM(u.quantity) AS quantity
    FROM usage_events u
    JOIN services s ON s.id = u.service_id
    WHERE u.started_at BETWEEN ${DATE_FROM} AND ${DATE_TO}
    GROUP BY s.name
)
SELECT service_name, quantity,
       RANK() OVER (ORDER BY quantity DESC) AS rank
FROM per_service
ORDER BY quantity DESC
LIMIT 10;"
fi


run usage_push "BEGIN;
EXPLAIN (ANALYZE, BUFFERS)
INSERT INTO usage_events (subscription_id, service_id, started_at, quantity)
VALUES (${SUBSCRIPTION_ID}, ${SERVICE_ID}, now(), 100);
ROLLBACK;"

echo "[explain] done -> ${OUT_DIR}/"
