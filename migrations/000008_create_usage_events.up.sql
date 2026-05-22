CREATE TABLE IF NOT EXISTS usage_events (
    id BIGSERIAL PRIMARY KEY,
    subscription_id BIGINT NOT NULL REFERENCES subscriptions (id),
    service_id BIGINT NOT NULL REFERENCES services (id),
    started_at TIMESTAMPTZ NOT NULL,
    quantity NUMERIC(14,4) NOT NULL
);
