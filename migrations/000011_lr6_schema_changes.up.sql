ALTER TABLE usage_events
    ADD COLUMN IF NOT EXISTS notes TEXT;

CREATE TABLE IF NOT EXISTS usage_event_tags (
    id BIGSERIAL PRIMARY KEY,
    usage_event_id BIGINT NOT NULL REFERENCES usage_events (id) ON DELETE CASCADE,
    tag VARCHAR(64) NOT NULL
);
