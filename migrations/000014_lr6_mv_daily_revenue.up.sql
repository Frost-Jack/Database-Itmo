CREATE MATERIALIZED VIEW IF NOT EXISTS mv_daily_revenue AS
SELECT date_trunc('day', issued_at)::date AS day,
       SUM(total_amount) AS total_revenue,
       COUNT(*) AS invoice_count
FROM invoices
GROUP BY 1;

CREATE UNIQUE INDEX IF NOT EXISTS mv_daily_revenue_day_uidx
    ON mv_daily_revenue (day);
