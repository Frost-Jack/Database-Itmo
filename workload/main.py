"""
OLTP:
  GET  /api/accounts/{id}/overview      1 SELECT + JOIN 4 tables
  POST /api/payments                    1 INSERT
  PATCH /api/subscriptions/{id}/status  1 UPDATE + 1 INSERT
OLAP:
  GET  /api/reports/revenue             SUM/GROUP BY by date interval
  GET  /api/reports/top-services        RANK() OVER for usage_events
Log/Time-series:ы
  POST /api/usage                       INSERT into usage_events
"""
import os
import random
from contextlib import contextmanager
from datetime import datetime, timezone

import psycopg2
import psycopg2.errors
import psycopg2.extras
from psycopg2 import pool
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel

POSTGRES_HOST = os.environ["POSTGRES_HOST"]
POSTGRES_PORT = os.environ.get("POSTGRES_PORT", "5432")
POSTGRES_DB = os.environ["POSTGRES_DB"]
POSTGRES_USER = os.environ["POSTGRES_USER"]
POSTGRES_PASSWORD = os.environ["POSTGRES_PASSWORD"]

DB_POOL = pool.ThreadedConnectionPool(
    minconn=2,
    maxconn=20,
    host=POSTGRES_HOST,
    port=POSTGRES_PORT,
    dbname=POSTGRES_DB,
    user=POSTGRES_USER,
    password=POSTGRES_PASSWORD,
)


@contextmanager
def get_cursor(commit: bool = False):
    conn = DB_POOL.getconn()
    try:
        with conn.cursor(cursor_factory=psycopg2.extras.RealDictCursor) as cur:
            yield cur
        if commit:
            conn.commit()
        else:
            conn.rollback()
    except Exception:
        conn.rollback()
        raise
    finally:
        DB_POOL.putconn(conn)


def _relation_exists(name: str) -> bool:
    try:
        with get_cursor() as cur:
            cur.execute("SELECT to_regclass(%s) IS NOT NULL AS x", (name,))
            return bool(cur.fetchone()["x"])
    except Exception:
        return False


print(
    f"[workload] startup snapshot: "
    f"mv_daily_revenue={_relation_exists('mv_daily_revenue')} "
    f"usage_event_tags={_relation_exists('usage_event_tags')}",
    flush=True,
)


app = FastAPI(title="billing-workload")


from fastapi import Request
from fastapi.responses import JSONResponse


@app.exception_handler(psycopg2.errors.ForeignKeyViolation)
def on_fk_violation(_req: Request, exc: psycopg2.errors.ForeignKeyViolation):
    return JSONResponse(status_code=422, content={"detail": "FK violation", "constraint": getattr(exc.diag, "constraint_name", None)})


@app.exception_handler(psycopg2.errors.IntegrityError)
def on_integrity_error(_req: Request, exc: psycopg2.errors.IntegrityError):
    return JSONResponse(status_code=422, content={"detail": "integrity violation", "constraint": getattr(exc.diag, "constraint_name", None)})


@app.get("/api/_meta")
def meta(sample: int = 1000):
    sample = max(10, min(sample, 5000))
    with get_cursor() as cur:
        cur.execute(
            "SELECT id FROM accounts ORDER BY random() LIMIT %s", (sample,)
        )
        account_ids = [r["id"] for r in cur.fetchall()]
        cur.execute(
            "SELECT id FROM subscriptions ORDER BY random() LIMIT %s", (sample,)
        )
        subscription_ids = [r["id"] for r in cur.fetchall()]
        cur.execute("SELECT id FROM services ORDER BY id")
        service_ids = [r["id"] for r in cur.fetchall()]
    return {
        "account_ids": account_ids,
        "subscription_ids": subscription_ids,
        "service_ids": service_ids,
    }


# OLTP

@app.get("/api/accounts/{account_id}/overview")
def account_overview(account_id: int):
    with get_cursor() as cur:
        cur.execute(
            """
            SELECT a.id, a.balance, a.status AS account_status,
                   c.display_name, c.client_group,
                   s.id AS subscription_id, s.status AS subscription_status,
                   tp.name AS tariff_name, tp.monthly_fee
            FROM accounts a
            JOIN customers c ON c.id = a.customer_id
            LEFT JOIN subscriptions s
                   ON s.account_id = a.id AND s.status = 'active'
            LEFT JOIN tariff_plans tp ON tp.id = s.tariff_plan_id
            WHERE a.id = %s
            """,
            (account_id,),
        )
        row = cur.fetchone()
    if not row:
        raise HTTPException(404, "account not found")
    return row


class PaymentIn(BaseModel):
    account_id: int
    amount: float


@app.post("/api/payments")
def create_payment(payment: PaymentIn):
    with get_cursor(commit=True) as cur:
        cur.execute(
            """
            INSERT INTO payments (account_id, amount, status, paid_at)
            VALUES (%s, %s, 'succeeded', now())
            RETURNING id, account_id, amount, status, paid_at
            """,
            (payment.account_id, payment.amount),
        )
        return cur.fetchone()


class StatusUpdate(BaseModel):
    status: str


@app.patch("/api/subscriptions/{subscription_id}/status")
def update_subscription_status(subscription_id: int, body: StatusUpdate):
    with get_cursor(commit=True) as cur:
        cur.execute(
            """
            UPDATE subscriptions
               SET status = %s
             WHERE id = %s
             RETURNING status
            """,
            (body.status, subscription_id),
        )
        prev = cur.fetchone()
        if not prev:
            raise HTTPException(404, "subscription not found")
        cur.execute(
            """
            INSERT INTO subscription_status_history
                (subscription_id, old_status, new_status, changed_at)
            VALUES (%s, %s, %s, now())
            """,
            (subscription_id, prev["status"], body.status),
        )
    return {"subscription_id": subscription_id, "status": body.status}


# OLAP

_REVENUE_FROM_INVOICES = """
SELECT date_trunc('day', issued_at)::date AS day,
       SUM(total_amount) AS total_revenue,
       COUNT(*) AS invoice_count
FROM invoices
WHERE issued_at BETWEEN %s AND %s
GROUP BY 1
ORDER BY 1
"""

_REVENUE_FROM_MATVIEW = """
SELECT day, total_revenue, invoice_count
FROM mv_daily_revenue
WHERE day BETWEEN %s::date AND %s::date
ORDER BY day
"""


@app.get("/api/reports/revenue")
def report_revenue(date_from: str, date_to: str):
    try:
        with get_cursor() as cur:
            cur.execute(_REVENUE_FROM_MATVIEW, (date_from, date_to))
            return cur.fetchall()
    except psycopg2.errors.UndefinedTable:
        with get_cursor() as cur:
            cur.execute(_REVENUE_FROM_INVOICES, (date_from, date_to))
            return cur.fetchall()


_TOP_SERVICES_WITH_TAGS = """
WITH per_service AS (
    SELECT s.name AS service_name,
           COALESCE(t.tag, '(no-tag)') AS tag,
           SUM(u.quantity) AS quantity
    FROM usage_events u
    JOIN services s ON s.id = u.service_id
    LEFT JOIN usage_event_tags t ON t.usage_event_id = u.id
    WHERE u.started_at BETWEEN %s AND %s
    GROUP BY s.name, COALESCE(t.tag, '(no-tag)')
)
SELECT service_name, tag, quantity,
       RANK() OVER (ORDER BY quantity DESC) AS rank
FROM per_service
ORDER BY quantity DESC
LIMIT %s
"""

_TOP_SERVICES_SIMPLE = """
WITH per_service AS (
    SELECT s.name AS service_name,
           SUM(u.quantity) AS quantity
    FROM usage_events u
    JOIN services s ON s.id = u.service_id
    WHERE u.started_at BETWEEN %s AND %s
    GROUP BY s.name
)
SELECT service_name, quantity,
       RANK() OVER (ORDER BY quantity DESC) AS rank
FROM per_service
ORDER BY quantity DESC
LIMIT %s
"""


@app.get("/api/reports/top-services")
def report_top_services(date_from: str, date_to: str, limit: int = 10):
    try:
        with get_cursor() as cur:
            cur.execute(_TOP_SERVICES_WITH_TAGS, (date_from, date_to, limit))
            return cur.fetchall()
    except psycopg2.errors.UndefinedTable:
        with get_cursor() as cur:
            cur.execute(_TOP_SERVICES_SIMPLE, (date_from, date_to, limit))
            return cur.fetchall()


# Huge log

class UsageIn(BaseModel):
    subscription_id: int
    service_id: int
    quantity: float
    notes: str | None = None


_USAGE_INSERT_WITH_NOTES = """
INSERT INTO usage_events (subscription_id, service_id, started_at, quantity, notes)
VALUES (%s, %s, now(), %s, %s)
RETURNING id
"""

_USAGE_INSERT_SIMPLE = """
INSERT INTO usage_events (subscription_id, service_id, started_at, quantity)
VALUES (%s, %s, now(), %s)
RETURNING id
"""


@app.post("/api/usage")
def push_usage(event: UsageIn):
    try:
        with get_cursor(commit=True) as cur:
            cur.execute(
                _USAGE_INSERT_WITH_NOTES,
                (event.subscription_id, event.service_id, event.quantity, event.notes),
            )
            return cur.fetchone()
    except psycopg2.errors.UndefinedColumn:
        with get_cursor(commit=True) as cur:
            cur.execute(
                _USAGE_INSERT_SIMPLE,
                (event.subscription_id, event.service_id, event.quantity),
            )
            return cur.fetchone()


@app.get("/healthz")
def healthz():
    with get_cursor() as cur:
        cur.execute("SELECT 1 AS ok")
        return cur.fetchone()
