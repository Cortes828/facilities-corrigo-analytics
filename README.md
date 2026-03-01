
📊 Facilities Corrigo Analytics (Postgres)

This project simulates a real-world facilities work order analytics pipeline, inspired by Corrigo-style maintenance data. The goal was to take messy operational data and turn it into something clean, reliable, and useful for decision-making.

I focused on Kimball-style data engineering fundamentals: grain selection, data quality handling, dimensional modeling, and building analytics-ready outputs.

---

## What this project shows

This project demonstrates my ability to:

* Design an end-to-end SQL pipeline (raw → staging → analytics)
* Work with imperfect data (null keys, header rows, typos)
* Choose the correct grain based on how the data actually behaves
* Build Kimball-style star schemas with facts and dimensions
* Create both atomic and summary fact tables
* Produce business-facing views for reporting and dashboards

---

## Data source

The dataset is synthetic, modeled after facilities work order data you might see in systems like Corrigo.

Each record represents maintenance activity tied to:

* a work order
* a vendor
* an asset
* a store location
* a category (HVAC, Refrigeration, Safety, etc.)

---

## Data model overview

Dimensions created:

* **Location** – store or site where work occurred
* **Vendor** – company performing the work
* **Asset** – equipment being serviced
* **Work Order Category** – type of maintenance

Each dimension uses a surrogate key and enforces uniqueness.

---

### Fact tables

Atomic fact: 'fact_work_order_line'

Grain: One row per work-order line item

This preserves the lowest level of detail available and avoids incorrect aggregation.

#### Summary fact: 'fact_work_order'

Grain: One row per work order

This is built from the atomic fact and is designed for executive-level reporting.

---

## Pipeline flow

```
raw.work_orders_flat
  → staging (typed + cleaned)
    → validated staging view
      → atomic fact (line items)
        → summary fact (work orders)
          → analytics views
```

---

## Data quality decisions

* Rows missing a work order number are quarantined and excluded from facts
* Header rows accidentally imported as data are removed
* Known misspellings (e.g. “Refrigreation”) are filtered out
* Dates, currency, and text fields are standardized in staging

These decisions are documented directly in the SQL.

---

## Analytics views

The project includes final views intended for dashboards or ad-hoc analysis:

* **Monthly cost by location**
* **Vendor scorecard**
* **Category performance and completion time**

These views are what analysts or BI tools would typically consume.

---

## How to run the project

1. Create a Postgres database
2. Load the CSV into 'raw.work_orders_flat'
3. Run 'sql/01_build_pipeline.sql'
4. Run 'sql/02_views.sql'
5. Query the views in the 'analytics' schema

---

## Tools used

* PostgreSQL
* pgAdmin
* SQL (Kimball-style dimensional modeling)

---

##Author and Date

By Anthony Cortes

02/28/2026
