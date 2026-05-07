CREATE TABLE IF NOT EXISTS passports (
    id BIGSERIAL PRIMARY KEY,
    series VARCHAR(8) NOT NULL,
    number VARCHAR(16) NOT NULL,
    UNIQUE (series, number)
);

CREATE TABLE IF NOT EXISTS customers (
    id BIGSERIAL PRIMARY KEY,
    passport_id BIGINT NOT NULL UNIQUE REFERENCES passports (id),
    display_name VARCHAR(255) NOT NULL,
    client_group client_group NOT NULL DEFAULT 'regular'
);
