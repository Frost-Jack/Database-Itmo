DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_matviews WHERE matviewname = 'mv_daily_revenue') THEN
        REFRESH MATERIALIZED VIEW mv_daily_revenue;
    ELSE
        CREATE MATERIALIZED VIEW mv_daily_revenue AS
        SELECT date_trunc('day', issued_at)::date AS day,
               SUM(total_amount) AS total_revenue,
               COUNT(*) AS invoice_count
        FROM invoices
        GROUP BY 1;
    END IF;
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS mv_daily_revenue_day_uidx
    ON mv_daily_revenue (day);
