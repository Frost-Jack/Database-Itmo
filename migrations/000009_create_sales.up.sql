CREATE TABLE IF NOT EXISTS sales (
    id BIGSERIAL PRIMARY KEY,
    client_group client_group NOT NULL UNIQUE,
    discount_percent NUMERIC(5,2) NOT NULL
);

INSERT INTO sales (client_group, discount_percent) VALUES
    ('regular',   0.00),
    ('student',  10.00),
    ('vip',      15.00),
    ('corporate', 20.00),
    ('employee', 25.00)
ON CONFLICT (client_group) DO NOTHING;

ALTER TABLE customers
    ADD CONSTRAINT customers_client_group_fkey
    FOREIGN KEY (client_group) REFERENCES sales (client_group);
