/* ============================================================
   corrigo facilities analytics : End-to-end SQL (Kimball-style)
   Assumptions:
   - raw.work_orders_flat already exists and is loaded from CSV
   - Columns in raw.work_orders_flat:
       wo_number, store_location, vendor, asset, wo_category,
       created_date, completed_date, total_expense
   ============================================================ */

-- 0) Schemas
CREATE SCHEMA IF NOT EXISTS raw;
CREATE SCHEMA IF NOT EXISTS analytics;

-- 1) Raw data quality hotfix (remove header-row-imported-as-data if present)
DELETE FROM raw.work_orders_flat
WHERE created_date = 'Created'
  AND completed_date = 'Completed';

-- 2) STAGING (typed + cleaned)
DROP TABLE IF EXISTS analytics.stg_work_orders CASCADE;

CREATE TABLE analytics.stg_work_orders AS
SELECT
  TRIM(wo_number)       AS wo_number,
  TRIM(store_location)  AS store_location,
  TRIM(vendor)          AS vendor,
  TRIM(asset)           AS asset,
  TRIM(wo_category)     AS wo_category,

  NULLIF(TRIM(created_date), '')::date   AS created_date,
  NULLIF(TRIM(completed_date), '')::date AS completed_date,

  NULLIF(
    REPLACE(REPLACE(TRIM(total_expense), '$', ''), ',', ''),
    ''
  )::numeric(12,2) AS total_expense
FROM raw.work_orders_flat;

-- Optional: quarantine a known misspelling (remove these rows)
DELETE FROM analytics.stg_work_orders
WHERE LOWER(TRIM(wo_category)) = 'refrigreation';

-- 3) Quarantine rows that cannot participate in WO-based facts (missing WO#)
DROP TABLE IF EXISTS analytics.work_orders_missing_wo;

CREATE TABLE analytics.work_orders_missing_wo AS
SELECT *
FROM analytics.stg_work_orders
WHERE wo_number IS NULL OR wo_number = '';

-- 4) Valid staging view (enforces population eligible for facts)
CREATE OR REPLACE VIEW analytics.vw_stg_work_orders_valid AS
SELECT *
FROM analytics.stg_work_orders
WHERE wo_number IS NOT NULL AND wo_number <> '';

-- 5) DIMENSIONS (surrogate keys)
-- 5a) Location
DROP TABLE IF EXISTS analytics.dim_location CASCADE;

CREATE TABLE analytics.dim_location AS
SELECT DISTINCT store_location
FROM analytics.vw_stg_work_orders_valid
WHERE store_location IS NOT NULL AND store_location <> '';

ALTER TABLE analytics.dim_location
ADD COLUMN location_key BIGSERIAL PRIMARY KEY;

ALTER TABLE analytics.dim_location
ADD CONSTRAINT dim_location_store_location_uk UNIQUE (store_location);

-- 5b) Vendor
DROP TABLE IF EXISTS analytics.dim_vendor CASCADE;

CREATE TABLE analytics.dim_vendor AS
SELECT DISTINCT vendor
FROM analytics.vw_stg_work_orders_valid
WHERE vendor IS NOT NULL AND vendor <> '';

ALTER TABLE analytics.dim_vendor
ADD COLUMN vendor_key BIGSERIAL PRIMARY KEY;

ALTER TABLE analytics.dim_vendor
ADD CONSTRAINT dim_vendor_vendor_uk UNIQUE (vendor);

-- 5c) Asset
DROP TABLE IF EXISTS analytics.dim_asset CASCADE;

CREATE TABLE analytics.dim_asset AS
SELECT DISTINCT asset
FROM analytics.vw_stg_work_orders_valid
WHERE asset IS NOT NULL AND asset <> '';

ALTER TABLE analytics.dim_asset
ADD COLUMN asset_key BIGSERIAL PRIMARY KEY;

ALTER TABLE analytics.dim_asset
ADD CONSTRAINT dim_asset_asset_uk UNIQUE (asset);

-- 5d) Work Order Category (trimmed)
DROP TABLE IF EXISTS analytics.dim_wo_category CASCADE;

CREATE TABLE analytics.dim_wo_category AS
SELECT DISTINCT wo_category
FROM analytics.vw_stg_work_orders_valid
WHERE wo_category IS NOT NULL AND wo_category <> '';

ALTER TABLE analytics.dim_wo_category
ADD COLUMN wo_category_key BIGSERIAL PRIMARY KEY;

ALTER TABLE analytics.dim_wo_category
ADD CONSTRAINT dim_wo_category_uk UNIQUE (wo_category);

-- 6) ATOMIC FACT (line-item grain)
-- Grain = one row per (WO#, Vendor, Asset, Created, Completed, Expense)
DROP TABLE IF EXISTS analytics.fact_work_order_line;

CREATE TABLE analytics.fact_work_order_line AS
SELECT
  ROW_NUMBER() OVER (
    ORDER BY wo_number, vendor, asset, created_date, completed_date, total_expense
  ) AS work_order_line_id,

  wo_number,
  store_location,
  vendor,
  asset,
  wo_category,
  created_date,
  completed_date,
  total_expense

FROM analytics.vw_stg_work_orders_valid;

ALTER TABLE analytics.fact_work_order_line
ADD CONSTRAINT fact_work_order_line_pk PRIMARY KEY (work_order_line_id);

-- 6b) Wire dimension keys into atomic fact
ALTER TABLE analytics.fact_work_order_line
ADD COLUMN location_key BIGINT,
ADD COLUMN vendor_key BIGINT,
ADD COLUMN asset_key BIGINT,
ADD COLUMN wo_category_key BIGINT;

UPDATE analytics.fact_work_order_line f
SET location_key = d.location_key
FROM analytics.dim_location d
WHERE f.store_location = d.store_location;

UPDATE analytics.fact_work_order_line f
SET vendor_key = d.vendor_key
FROM analytics.dim_vendor d
WHERE f.vendor = d.vendor;

UPDATE analytics.fact_work_order_line f
SET asset_key = d.asset_key
FROM analytics.dim_asset d
WHERE f.asset = d.asset;

UPDATE analytics.fact_work_order_line f
SET wo_category_key = d.wo_category_key
FROM analytics.dim_wo_category d
WHERE f.wo_category = d.wo_category;

-- Validate all keys mapped (should be 0 across the board)
SELECT
  SUM((location_key IS NULL)::int)    AS missing_location,
  SUM((vendor_key IS NULL)::int)      AS missing_vendor,
  SUM((asset_key IS NULL)::int)       AS missing_asset,
  SUM((wo_category_key IS NULL)::int) AS missing_category
FROM analytics.fact_work_order_line;

-- Add foreign keys (atomic fact)
ALTER TABLE analytics.fact_work_order_line
ADD CONSTRAINT fwol_location_fk FOREIGN KEY (location_key) REFERENCES analytics.dim_location(location_key);

ALTER TABLE analytics.fact_work_order_line
ADD CONSTRAINT fwol_vendor_fk FOREIGN KEY (vendor_key) REFERENCES analytics.dim_vendor(vendor_key);

ALTER TABLE analytics.fact_work_order_line
ADD CONSTRAINT fwol_asset_fk FOREIGN KEY (asset_key) REFERENCES analytics.dim_asset(asset_key);

ALTER TABLE analytics.fact_work_order_line
ADD CONSTRAINT fwol_category_fk FOREIGN KEY (wo_category_key) REFERENCES analytics.dim_wo_category(wo_category_key);

-- 7) SUMMARY FACT (WO-level grain) built from atomic fact
DROP TABLE IF EXISTS analytics.fact_work_order;

CREATE TABLE analytics.fact_work_order AS
SELECT
  wo_number,
  MIN(created_date)   AS created_date,
  MAX(completed_date) AS completed_date,
  SUM(total_expense)  AS total_expense,
  (MAX(completed_date) - MIN(created_date)) AS completion_days,

  -- Dominant keys (best effort). If a WO truly spans multiple, consider a bridge.
  MIN(location_key)    AS location_key,
  MIN(wo_category_key) AS wo_category_key,

  COUNT(*) AS line_items
FROM analytics.fact_work_order_line
GROUP BY wo_number;

ALTER TABLE analytics.fact_work_order
ADD CONSTRAINT fact_work_order_pk PRIMARY KEY (wo_number);

ALTER TABLE analytics.fact_work_order
ADD CONSTRAINT fwo_location_fk FOREIGN KEY (location_key) REFERENCES analytics.dim_location(location_key);

ALTER TABLE analytics.fact_work_order
ADD CONSTRAINT fwo_category_fk FOREIGN KEY (wo_category_key) REFERENCES analytics.dim_wo_category(wo_category_key);
