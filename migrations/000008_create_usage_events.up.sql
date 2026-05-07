CREATE TABLE IF NOT EXISTS usage_events (
    id BIGSERIAL PRIMARY KEY,
    subscription_id BIGINT NOT NULL REFERENCES subscriptions (id),
    service_id BIGINT NOT NULL REFERENCES services (id),
    started_at TIMESTAMPTZ NOT NULL,
    quantity NUMERIC(14,4) NOT NULL
);

CREATE INDEX IF NOT EXISTS usage_events_started_at_idx ON usage_events (started_at);
CREATE INDEX IF NOT EXISTS usage_events_subscription_started_idx ON usage_events (subscription_id, started_at);
