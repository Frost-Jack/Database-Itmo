import os
import random
import sys
from datetime import datetime, timedelta, timezone
from decimal import Decimal

import psycopg2
from psycopg2.extras import execute_values
from faker import Faker


APP_ENV = os.environ.get("APP_ENV", "dev")
if APP_ENV == "prod":
    print("[seed] APP_ENV=prod: отказываюсь сидировать продовую БД")
    sys.exit(0)

SEED_COUNT = int(os.environ.get("SEED_COUNT", "1000"))

faker = Faker("ru_RU")
Faker.seed(42)
random.seed(42)

conn = psycopg2.connect(
    host=os.environ["POSTGRES_HOST"],
    port=os.environ["POSTGRES_PORT"],
    dbname=os.environ["POSTGRES_DB"],
    user=os.environ["POSTGRES_USER"],
    password=os.environ["POSTGRES_PASSWORD"],
)
conn.autocommit = False
cur = conn.cursor()


def table_exists(name: str) -> bool:
    cur.execute("SELECT to_regclass(%s)", (name,))
    return cur.fetchone()[0] is not None


def row_count(table: str) -> int:
    cur.execute(f"SELECT COUNT(*) FROM {table}")
    return cur.fetchone()[0]


def step(table: str):
    def deco(fn):
        def wrapper():
            if not table_exists(table):
                print(f"[seed] {table}: таблицы нет, пропускаю")
                return
            n = row_count(table)
            if n > 0:
                print(f"[seed] {table}: уже {n} строк, пропускаю")
                return
            inserted = fn()
            print(f"[seed] {table}: добавлено {inserted} строк")
        return wrapper
    return deco


GROUPS = ["regular", "vip", "corporate", "student", "employee"]
SERVICE_DEFS = [
    ("voice", "minute", "Звонки по России"),
    ("voice", "minute", "Звонки внутри сети"),
    ("voice", "minute", "Международные звонки"),
    ("sms", "sms", "SMS по России"),
    ("sms", "sms", "SMS международные"),
    ("data", "mb", "Мобильный интернет"),
    ("data", "mb", "Интернет в роуминге"),
    ("subscription", "day", "Подписка Музыка"),
    ("subscription", "day", "Подписка Видео"),
    ("one_time", "event", "Перенос остатков"),
]
PLAN_DEFS = [
    ("Старт", Decimal("200.00")),
    ("Базовый", Decimal("500.00")),
    ("Оптимальный", Decimal("800.00")),
    ("Премиум", Decimal("1500.00")),
    ("Безлимит", Decimal("2500.00")),
    ("IoT-S", Decimal("50.00")),
    ("IoT-M", Decimal("150.00")),
    ("Корпоратив", Decimal("3000.00")),
    ("Студент", Decimal("300.00")),
    ("Пенсионный", Decimal("150.00")),
]


@step("sales")
def seed_sales():
    rows = [
        ("regular", Decimal("0.00")),
        ("student", Decimal("10.00")),
        ("employee", Decimal("25.00")),
        ("vip", Decimal("15.00")),
        ("corporate", Decimal("20.00")),
    ]
    execute_values(cur, "INSERT INTO sales (client_group, discount_percent) VALUES %s", rows)
    return len(rows)


@step("passports")
def seed_passports():
    seen = set()
    rows = []
    while len(rows) < SEED_COUNT:
        s = f"{random.randint(1000, 9999)}"
        n = f"{random.randint(100000, 999999)}"
        if (s, n) in seen:
            continue
        seen.add((s, n))
        rows.append((s, n))
    execute_values(
        cur,
        "INSERT INTO passports (series, number) VALUES %s",
        rows,
        page_size=2000,
    )
    return len(rows)


@step("customers")
def seed_customers():
    cur.execute("SELECT id FROM passports ORDER BY id")
    passport_ids = [r[0] for r in cur.fetchall()]
    weights = [60, 10, 5, 15, 10]  # regular, vip, corporate, student, employee
    rows = [
        (pid, faker.name(), random.choices(GROUPS, weights=weights)[0])
        for pid in passport_ids
    ]
    execute_values(
        cur,
        "INSERT INTO customers (passport_id, display_name, client_group) VALUES %s",
        rows,
        page_size=2000,
    )
    return len(rows)


@step("accounts")
def seed_accounts():
    cur.execute("SELECT id FROM customers ORDER BY id")
    customer_ids = [r[0] for r in cur.fetchall()]
    rows = []
    for cid in customer_ids:
        n = random.choices([1, 2, 3], weights=[80, 15, 5])[0]
        for _ in range(n):
            balance = Decimal(random.randint(-5000, 100000)) / Decimal(100)
            status = random.choices(["active", "blocked", "closed"], weights=[90, 5, 5])[0]
            rows.append((cid, balance, status))
    execute_values(
        cur,
        "INSERT INTO accounts (customer_id, balance, status) VALUES %s",
        rows,
        page_size=2000,
    )
    return len(rows)


@step("payment_methods")
def seed_payment_methods():
    cur.execute("SELECT id FROM customers ORDER BY id")
    customer_ids = [r[0] for r in cur.fetchall()]
    types = ["card", "sbp", "bank_transfer", "cash"]
    rows = []
    for cid in customer_ids:
        for _ in range(random.choices([1, 2, 3], weights=[60, 30, 10])[0]):
            rows.append((cid, random.choice(types)))
    execute_values(
        cur,
        "INSERT INTO payment_methods (customer_id, method_type) VALUES %s",
        rows,
        page_size=2000,
    )
    return len(rows)


@step("payments")
def seed_payments():
    cur.execute("SELECT id, customer_id FROM accounts")
    account_rows = cur.fetchall()
    cur.execute("SELECT id, customer_id FROM payment_methods")
    pm_by_customer = {}
    for pm_id, c_id in cur.fetchall():
        pm_by_customer.setdefault(c_id, []).append(pm_id)

    target = 10 * SEED_COUNT
    rows = []
    for _ in range(target):
        acc_id, c_id = random.choice(account_rows)
        pm_ids = pm_by_customer.get(c_id, [])
        pm_id = random.choice(pm_ids) if pm_ids else None
        amount = Decimal(random.randint(100, 500000)) / Decimal(100)
        status = random.choices(["succeeded", "pending", "failed"], weights=[85, 10, 5])[0]
        paid_at = (
            faker.date_time_between(start_date="-2y", end_date="now", tzinfo=timezone.utc)
            if status == "succeeded"
            else None
        )
        rows.append((acc_id, pm_id, amount, status, paid_at))
    execute_values(
        cur,
        "INSERT INTO payments (account_id, payment_method_id, amount, status, paid_at) VALUES %s",
        rows,
        page_size=5000,
    )
    return len(rows)


@step("msisdn_numbers")
def seed_msisdn_numbers():
    target = 2 * SEED_COUNT
    numbers = set()
    while len(numbers) < target:
        numbers.add(f"+7{random.randint(9000000000, 9999999999)}")
    rows = [(m,) for m in numbers]
    execute_values(
        cur,
        "INSERT INTO msisdn_numbers (msisdn) VALUES %s",
        rows,
        page_size=5000,
    )
    return len(rows)


@step("msisdn_assignments")
def seed_msisdn_assignments():
    cur.execute("SELECT id FROM msisdn_numbers ORDER BY id")
    msisdn_ids = [r[0] for r in cur.fetchall()]
    cur.execute("SELECT id FROM accounts ORDER BY id")
    account_ids = [r[0] for r in cur.fetchall()]

    rows = []
    for mid in msisdn_ids[: int(len(msisdn_ids) * 0.7)]:
        aid = random.choice(account_ids)
        assigned_at = faker.date_time_between(start_date="-2y", end_date="-1m", tzinfo=timezone.utc)
        released_at = None
        if random.random() < 0.2:
            released_at = assigned_at + timedelta(days=random.randint(30, 600))
        rows.append((mid, aid, assigned_at, released_at))
    execute_values(
        cur,
        "INSERT INTO msisdn_assignments (msisdn_id, account_id, assigned_at, released_at) VALUES %s",
        rows,
        page_size=2000,
    )
    return len(rows)


@step("services")
def seed_services():
    execute_values(
        cur,
        "INSERT INTO services (category, rate_unit, name) VALUES %s",
        SERVICE_DEFS,
    )
    return len(SERVICE_DEFS)


@step("tariff_plans")
def seed_tariff_plans():
    execute_values(
        cur,
        "INSERT INTO tariff_plans (name, monthly_fee) VALUES %s",
        PLAN_DEFS,
    )
    return len(PLAN_DEFS)


@step("tariff_plan_services")
def seed_tariff_plan_services():
    cur.execute("SELECT id FROM tariff_plans ORDER BY id")
    plan_ids = [r[0] for r in cur.fetchall()]
    cur.execute("SELECT id FROM services ORDER BY id")
    service_ids = [r[0] for r in cur.fetchall()]
    rows = []
    for pid in plan_ids:
        chosen = random.sample(service_ids, k=random.randint(4, len(service_ids)))
        for sid in chosen:
            included = Decimal(random.choice([0, 100, 500, 1000, 5000, 10000]))
            price = Decimal(random.randint(10, 500)) / Decimal(100)
            rows.append((pid, sid, included, price))
    execute_values(
        cur,
        "INSERT INTO tariff_plan_services "
        "(tariff_plan_id, service_id, included_quantity, price_per_unit) VALUES %s",
        rows,
        page_size=2000,
    )
    return len(rows)


@step("subscriptions")
def seed_subscriptions():
    cur.execute("SELECT id FROM accounts ORDER BY id")
    account_ids = [r[0] for r in cur.fetchall()]
    cur.execute("SELECT id FROM tariff_plans")
    plan_ids = [r[0] for r in cur.fetchall()]
    cur.execute("SELECT id FROM msisdn_numbers")
    msisdn_ids = [r[0] for r in cur.fetchall()]

    rows = []
    for aid in account_ids:
        msisdn = random.choice(msisdn_ids) if random.random() < 0.95 else None
        plan = random.choice(plan_ids)
        status = random.choices(
            ["active", "suspended", "terminated", "pending"], weights=[80, 5, 10, 5]
        )[0]
        started = faker.date_time_between(start_date="-2y", end_date="-1m", tzinfo=timezone.utc)
        ended = (
            started + timedelta(days=random.randint(60, 600))
            if status == "terminated"
            else None
        )
        rows.append((aid, plan, msisdn, status, started, ended))
    execute_values(
        cur,
        "INSERT INTO subscriptions "
        "(account_id, tariff_plan_id, msisdn_id, status, started_at, ended_at) VALUES %s",
        rows,
        page_size=2000,
    )
    return len(rows)


@step("subscription_status_history")
def seed_subscription_status_history():
    cur.execute("SELECT id, status, started_at FROM subscriptions")
    subs = cur.fetchall()
    rows = []
    for sid, current_status, started in subs:
        history = [(None, "pending", started)]
        if current_status != "pending":
            history.append(
                ("pending", "active", started + timedelta(minutes=random.randint(5, 120)))
            )
        if current_status == "suspended":
            history.append(
                ("active", "suspended", started + timedelta(days=random.randint(30, 300)))
            )
        if current_status == "terminated":
            history.append(
                ("active", "terminated", started + timedelta(days=random.randint(30, 600)))
            )
        for old, new, t in history:
            rows.append((sid, old, new, t))
    execute_values(
        cur,
        "INSERT INTO subscription_status_history "
        "(subscription_id, old_status, new_status, changed_at) VALUES %s",
        rows,
        page_size=5000,
    )
    return len(rows)


@step("billing_cycles")
def seed_billing_cycles():
    cur.execute("SELECT id FROM accounts ORDER BY id")
    account_ids = [r[0] for r in cur.fetchall()]
    rows = []
    today = datetime.now(timezone.utc).date()
    first_of_month = today.replace(day=1)
    for aid in account_ids:
        for k in range(5):
            month = first_of_month.month - (k + 1)
            year = first_of_month.year
            while month <= 0:
                month += 12
                year -= 1
            ps = first_of_month.replace(year=year, month=month, day=1)
            next_month = month + 1
            next_year = year
            if next_month > 12:
                next_month = 1
                next_year += 1
            pe = ps.replace(year=next_year, month=next_month, day=1) - timedelta(days=1)
            status = "closed" if k > 0 else "open"
            rows.append((aid, ps, pe, status))
    execute_values(
        cur,
        "INSERT INTO billing_cycles "
        "(account_id, period_start, period_end, status) VALUES %s",
        rows,
        page_size=5000,
    )
    return len(rows)


@step("charges")
def seed_charges():
    cur.execute("SELECT id, account_id FROM billing_cycles ORDER BY id")
    cycles = cur.fetchall()
    cur.execute("SELECT id, account_id FROM subscriptions")
    subs_by_account = {}
    for sid, aid in cur.fetchall():
        subs_by_account.setdefault(aid, []).append(sid)
    cur.execute("SELECT id FROM services")
    service_ids = [r[0] for r in cur.fetchall()]

    rows = []
    for cycle_id, aid in cycles:
        sub_ids = subs_by_account.get(aid, [])
        if not sub_ids:
            continue
        for _ in range(random.randint(2, 6)):
            sub_id = random.choice(sub_ids)
            srv = random.choice(service_ids) if random.random() < 0.7 else None
            qty = Decimal(random.randint(1, 1000))
            amt = Decimal(random.randint(50, 10000)) / Decimal(100)
            rows.append((cycle_id, sub_id, srv, qty, amt))
    execute_values(
        cur,
        "INSERT INTO charges "
        "(billing_cycle_id, subscription_id, service_id, quantity, amount) VALUES %s",
        rows,
        page_size=5000,
    )
    return len(rows)


@step("invoices")
def seed_invoices():
    cur.execute(
        """
        SELECT bc.id, COALESCE(SUM(c.amount), 0)
        FROM billing_cycles bc
        LEFT JOIN charges c ON c.billing_cycle_id = bc.id
        WHERE bc.status = 'closed'
        GROUP BY bc.id
    """
    )
    rows = []
    for cycle_id, total in cur.fetchall():
        status = random.choices(["paid", "overdue", "issued"], weights=[70, 20, 10])[0]
        issued_at = faker.date_time_between(start_date="-1y", end_date="-1d", tzinfo=timezone.utc)
        rows.append((cycle_id, total, status, issued_at))
    execute_values(
        cur,
        "INSERT INTO invoices "
        "(billing_cycle_id, total_amount, status, issued_at) VALUES %s",
        rows,
        page_size=5000,
    )
    return len(rows)


@step("invoice_items")
def seed_invoice_items():
    cur.execute(
        """
        SELECT i.id, c.id, c.quantity, c.amount
        FROM invoices i
        JOIN charges c ON c.billing_cycle_id = i.billing_cycle_id
    """
    )
    rows = [(inv_id, ch_id, qty, amt) for inv_id, ch_id, qty, amt in cur.fetchall()]
    execute_values(
        cur,
        "INSERT INTO invoice_items "
        "(invoice_id, charge_id, quantity, amount) VALUES %s",
        rows,
        page_size=5000,
    )
    return len(rows)


@step("usage_event_tags")
def seed_usage_event_tags():
    cur.execute("SELECT id FROM usage_events ORDER BY id")
    event_ids = [r[0] for r in cur.fetchall()]
    if not event_ids:
        return 0
    tags = ["mobile", "wifi", "roaming", "vpn", "iot", "test", "billable"]
    rows = []
    for eid in event_ids:
        if random.random() < 0.3:
            rows.append((eid, random.choice(tags)))
    execute_values(
        cur,
        "INSERT INTO usage_event_tags (usage_event_id, tag) VALUES %s",
        rows,
        page_size=10000,
    )
    return len(rows)


@step("usage_events")
def seed_usage_events():
    cur.execute("SELECT id FROM subscriptions ORDER BY id")
    sub_ids = [r[0] for r in cur.fetchall()]
    cur.execute("SELECT id FROM services")
    service_ids = [r[0] for r in cur.fetchall()]

    target = 100 * SEED_COUNT
    rows = []
    batch = 10000
    inserted = 0
    for i in range(target):
        sub_id = random.choice(sub_ids)
        srv = random.choice(service_ids)
        started = faker.date_time_between(start_date="-6M", end_date="now", tzinfo=timezone.utc)
        qty = Decimal(random.randint(1, 3600)) / Decimal(10)
        rows.append((sub_id, srv, started, qty))
        if len(rows) >= batch:
            execute_values(
                cur,
                "INSERT INTO usage_events "
                "(subscription_id, service_id, started_at, quantity) VALUES %s",
                rows,
                page_size=batch,
            )
            inserted += len(rows)
            rows = []
    if rows:
        execute_values(
            cur,
            "INSERT INTO usage_events "
            "(subscription_id, service_id, started_at, quantity) VALUES %s",
            rows,
            page_size=batch,
        )
        inserted += len(rows)
    return inserted


def main():
    print(f"[seed] APP_ENV={APP_ENV}, SEED_COUNT={SEED_COUNT}")
    seed_sales()
    seed_passports()
    seed_customers()
    seed_accounts()
    seed_payment_methods()
    seed_payments()
    seed_msisdn_numbers()
    seed_msisdn_assignments()
    seed_services()
    seed_tariff_plans()
    seed_tariff_plan_services()
    seed_subscriptions()
    seed_subscription_status_history()
    seed_billing_cycles()
    seed_charges()
    seed_invoices()
    seed_invoice_items()
    seed_usage_events()
    seed_usage_event_tags()
    conn.commit()
    cur.close()
    conn.close()
    print("[seed] готово")


if __name__ == "__main__":
    main()
