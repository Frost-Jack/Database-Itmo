CREATE TABLE IF NOT EXISTS subscriptions (
    id BIGSERIAL PRIMARY KEY,
    account_id BIGINT NOT NULL REFERENCES accounts (id),
    tariff_plan_id BIGINT NOT NULL REFERENCES tariff_plans (id),
    msisdn_id BIGINT REFERENCES msisdn_numbers (id),
    status subscription_status NOT NULL DEFAULT 'pending',
    started_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    ended_at TIMESTAMPTZ
);

CREATE TABLE IF NOT EXISTS subscription_status_history (
    id BIGSERIAL PRIMARY KEY,
    subscription_id BIGINT NOT NULL REFERENCES subscriptions (id),
    old_status subscription_status,
    new_status subscription_status NOT NULL,
    changed_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
