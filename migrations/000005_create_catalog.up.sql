CREATE TABLE IF NOT EXISTS services (
    id BIGSERIAL PRIMARY KEY,
    category service_category NOT NULL,
    rate_unit rate_unit NOT NULL,
    name VARCHAR(255) NOT NULL UNIQUE
);

CREATE TABLE IF NOT EXISTS tariff_plans (
    id BIGSERIAL PRIMARY KEY,
    name VARCHAR(255) NOT NULL UNIQUE,
    monthly_fee NUMERIC(14,2) NOT NULL
);

CREATE TABLE IF NOT EXISTS tariff_plan_services (
    id BIGSERIAL PRIMARY KEY,
    tariff_plan_id BIGINT NOT NULL REFERENCES tariff_plans (id),
    service_id BIGINT NOT NULL REFERENCES services (id),
    included_quantity NUMERIC(14,4) NOT NULL DEFAULT 0,
    price_per_unit NUMERIC(14,4) NOT NULL DEFAULT 0,
    UNIQUE (tariff_plan_id, service_id)
);
