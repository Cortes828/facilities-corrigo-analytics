-- 8b) Vendor scorecard (atomic, accurate)
CREATE OR REPLACE VIEW analytics.vw_vendor_scorecard AS
SELECT
  v.vendor,
  COUNT(*)                    AS line_items,
  COUNT(DISTINCT f.wo_number) AS work_orders,
  SUM(f.total_expense)        AS total_cost,
  ROUND(AVG(f.total_expense), 2) AS avg_line_item_cost
FROM analytics.fact_work_order_line f
JOIN analytics.dim_vendor v
  ON f.vendor_key = v.vendor_key
GROUP BY 1
ORDER BY total_cost DESC;

-- 8c) Category performance (summary)
CREATE OR REPLACE VIEW analytics.vw_category_performance AS
SELECT
  c.wo_category,
  COUNT(*)               AS work_orders,
  SUM(f.total_expense)   AS total_cost,
  ROUND(AVG(f.total_expense), 2) AS avg_cost,
  ROUND(AVG(f.completion_days)::numeric, 2) AS avg_completion_days
FROM analytics.fact_work_order f
JOIN analytics.dim_wo_category c
  ON f.wo_category_key = c.wo_category_key
GROUP BY 1
ORDER BY total_cost DESC;

-- 9) Quick sanity checks 
SELECT COUNT(*) AS stg_rows FROM analytics.stg_work_orders;
SELECT COUNT(*) AS atomic_rows FROM analytics.fact_work_order_line;
SELECT COUNT(*) AS wo_rows FROM analytics.fact_work_order;

SELECT * FROM analytics.vw_location_monthly_cost LIMIT 20;
SELECT * FROM analytics.vw_vendor_scorecard LIMIT 20;
SELECT * FROM analytics.vw_category_performance LIMIT 50;
