CREATE TABLE IF NOT EXISTS msisdn_numbers (
    id BIGSERIAL PRIMARY KEY,
    msisdn VARCHAR(16) NOT NULL UNIQUE
);

CREATE TABLE IF NOT EXISTS msisdn_assignments (
    id BIGSERIAL PRIMARY KEY,
    msisdn_id BIGINT NOT NULL REFERENCES msisdn_numbers (id),
    account_id BIGINT NOT NULL REFERENCES accounts (id),
    assigned_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    released_at TIMESTAMPTZ
);
