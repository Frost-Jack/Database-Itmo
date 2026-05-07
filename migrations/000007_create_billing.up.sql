CREATE TABLE IF NOT EXISTS billing_cycles (
    id BIGSERIAL PRIMARY KEY,
    account_id BIGINT NOT NULL REFERENCES accounts (id),
    period_start DATE NOT NULL,
    period_end DATE NOT NULL,
    status billing_cycle_status NOT NULL DEFAULT 'open'
);

CREATE TABLE IF NOT EXISTS charges (
    id BIGSERIAL PRIMARY KEY,
    billing_cycle_id BIGINT NOT NULL REFERENCES billing_cycles (id),
    subscription_id BIGINT NOT NULL REFERENCES subscriptions (id),
    service_id BIGINT REFERENCES services (id),
    quantity NUMERIC(14,4) NOT NULL,
    amount NUMERIC(14,2) NOT NULL,
    charged_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS invoices (
    id BIGSERIAL PRIMARY KEY,
    billing_cycle_id BIGINT NOT NULL UNIQUE REFERENCES billing_cycles (id),
    total_amount NUMERIC(14,2) NOT NULL,
    status invoice_status NOT NULL DEFAULT 'issued',
    issued_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS invoice_items (
    id BIGSERIAL PRIMARY KEY,
    invoice_id BIGINT NOT NULL REFERENCES invoices (id),
    charge_id BIGINT REFERENCES charges (id),
    quantity NUMERIC(14,4) NOT NULL,
    amount NUMERIC(14,2) NOT NULL
);
