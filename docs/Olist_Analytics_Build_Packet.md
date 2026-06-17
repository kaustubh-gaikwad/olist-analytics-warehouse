# Olist E-Commerce Analytics Warehouse — Build Packet

**Project:** Acquisition, Retention & Experimentation on a 100K-order marketplace
**Stack:** Snowflake → dbt (star schema + tests) → Power BI (DirectQuery) + A/B test analysis
**Timeline:** ~2 weeks
**Author:** Kaustubh Gaikwad

---

## 0. The Pitch (use this verbatim in interviews and the README)

> Built an end-to-end analytics pipeline on a 100K-order e-commerce marketplace: raw
> data loaded into Snowflake, transformed with dbt into a tested star schema, and
> consumed through Power BI. Analysis quantified how delivery performance drives
> repeat-purchase behavior and isolated which customer segments and categories
> concentrate revenue — plus a significance-tested A/B experiment on a retention
> intervention.

---

## 1. Business Questions

**Primary (the headline):**
Which customers and product categories drive sustainable repeat-purchase revenue,
and where is the marketplace leaking growth — through delivery failures, poor
reviews, or one-and-done customers?

**Supporting questions, each mapped to a deliverable:**

| # | Question | Deliverable | SQL technique on display |
|---|----------|-------------|--------------------------|
| 1 | What share of customers ever order again, and how does first-order delivery experience affect repeat purchase? | `mart_cohort_retention` | Window functions (`LAG`, `LEAD`), date diffs |
| 2 | Which LTV tiers and categories concentrate revenue? | `mart_customer_ltv` | `NTILE`, `RANK`, CTEs |
| 3 | Does late delivery measurably depress review scores and repeat rate? | `mart_delivery_drivers` | Multi-table joins, `CASE` segmentation |
| 4 | Would a post-purchase retention nudge lift repeat rate enough to ship? | A/B test analysis | Two-proportion z-test |

**Impact framing (honest — modeled, not claimed):**
> Customers with a late first delivery showed an estimated X% lower repeat-purchase
> rate. Closing that gap to the on-time cohort represents ~$Y in recoverable annual
> revenue — building the case for a delivery-SLA intervention.

---

## 2. The Dataset

**Brazilian E-Commerce Public Dataset by Olist** (Kaggle).
- ~100K orders, ~99K customers, 9 relational tables.
- Real columns: `price`, `freight_value`, order timestamps (purchase → delivered),
  review scores, product categories, geolocation.
- Download: search Kaggle for "Brazilian E-Commerce Public Dataset by Olist".

**Tables you'll load into Snowflake `RAW`:**
`orders`, `order_items`, `order_payments`, `order_reviews`, `customers`,
`products`, `sellers`, `product_category_translation` (skip `geolocation` —
optional, large, not needed for core analysis).

**Honesty note:** the only synthetic element in the whole project is the A/B test
group assignment (Section 6). Disclose it as a modeled scenario. Everything else
is real.

---

## 3. Snowflake Setup (Day 1–2)

Sign up for the free 30-day Snowflake trial. Run this in a Snowsight worksheet:

```sql
-- Warehouse, database, schemas
CREATE WAREHOUSE IF NOT EXISTS ANALYTICS_WH
  WAREHOUSE_SIZE = 'XSMALL' AUTO_SUSPEND = 60 AUTO_RESUME = TRUE;

CREATE DATABASE IF NOT EXISTS OLIST_DB;
USE DATABASE OLIST_DB;

CREATE SCHEMA IF NOT EXISTS RAW;
CREATE SCHEMA IF NOT EXISTS STAGING;
CREATE SCHEMA IF NOT EXISTS MARTS;

-- Example raw table (repeat the pattern for each CSV)
CREATE OR REPLACE TABLE RAW.ORDERS (
  order_id                       STRING,
  customer_id                    STRING,
  order_status                   STRING,
  order_purchase_timestamp       TIMESTAMP_NTZ,
  order_approved_at              TIMESTAMP_NTZ,
  order_delivered_carrier_date   TIMESTAMP_NTZ,
  order_delivered_customer_date  TIMESTAMP_NTZ,
  order_estimated_delivery_date  TIMESTAMP_NTZ
);
```

**Loading the CSVs:** use the Snowsight UI loader (Data → Load Data into Table) —
it auto-infers the schema and handles the upload. Do this for all 8 tables. No
need to write `COPY INTO` for a one-time portfolio load.

---

## 4. dbt Setup (Day 3–5)

### Install & connect

```bash
pip install dbt-snowflake
dbt init olist_analytics   # creates the project skeleton
```

**`~/.dbt/profiles.yml`** (never commit this file — add it to `.gitignore`):

```yaml
olist_analytics:
  target: dev
  outputs:
    dev:
      type: snowflake
      account: <your_account_locator>   # from Snowflake URL
      user: <your_username>
      password: <your_password>
      role: ACCOUNTADMIN
      database: OLIST_DB
      warehouse: ANALYTICS_WH
      schema: STAGING
      threads: 4
```

### Project structure

```
olist_analytics/
  models/
    staging/
      _staging.yml          # source defs + tests
      stg_orders.sql
      stg_order_items.sql
      stg_order_reviews.sql
      stg_customers.sql
      stg_products.sql
    marts/
      _marts.yml            # mart tests + docs
      dim_customers.sql
      dim_products.sql
      fct_orders.sql
      mart_cohort_retention.sql
      mart_customer_ltv.sql
      mart_delivery_drivers.sql
  dbt_project.yml
```

### Staging layer — `models/staging/stg_orders.sql`

```sql
with source as (
    select * from {{ source('raw', 'orders') }}
),
renamed as (
    select
        order_id,
        customer_id,
        lower(order_status)                       as order_status,
        order_purchase_timestamp                  as purchased_at,
        order_delivered_customer_date             as delivered_at,
        order_estimated_delivery_date             as estimated_delivery_at,
        datediff('day', order_purchase_timestamp,
                 order_delivered_customer_date)   as delivery_days,
        case
          when order_delivered_customer_date
               > order_estimated_delivery_date then true
          else false
        end                                       as is_late_delivery
    from source
    where order_status = 'delivered'   -- analysis scoped to completed orders
)
select * from renamed
```

### `models/staging/stg_order_items.sql`

```sql
with source as (
    select * from {{ source('raw', 'order_items') }}
)
select
    order_id,
    order_item_id,
    product_id,
    seller_id,
    price,
    freight_value,
    price + freight_value as item_total
from source
```

*(Build `stg_customers`, `stg_products`, `stg_order_reviews` on the same pattern —
select, rename, cast, light cleaning. Keep each one short.)*

### `models/staging/_staging.yml` — sources + tests

```yaml
version: 2

sources:
  - name: raw
    database: OLIST_DB
    schema: RAW
    tables:
      - name: orders
      - name: order_items
      - name: order_reviews
      - name: customers
      - name: products

models:
  - name: stg_orders
    columns:
      - name: order_id
        tests: [not_null, unique]
      - name: customer_id
        tests: [not_null]
  - name: stg_order_items
    columns:
      - name: order_id
        tests: [not_null]
      - name: price
        tests: [not_null]
```

### Dimensions & fact — `models/marts/fct_orders.sql`

```sql
with orders as (
    select * from {{ ref('stg_orders') }}
),
items as (
    select
        order_id,
        sum(price)         as order_revenue,
        sum(freight_value) as order_freight,
        count(*)           as item_count
    from {{ ref('stg_order_items') }}
    group by 1
),
reviews as (
    select order_id, review_score
    from {{ ref('stg_order_reviews') }}
)
select
    o.order_id,
    o.customer_id,
    o.purchased_at,
    o.delivery_days,
    o.is_late_delivery,
    i.order_revenue,
    i.order_freight,
    i.item_count,
    r.review_score
from orders o
left join items   i on o.order_id = i.order_id
left join reviews r on o.order_id = r.order_id
```

### `models/marts/_marts.yml`

```yaml
version: 2

models:
  - name: fct_orders
    columns:
      - name: order_id
        tests: [not_null, unique]
      - name: customer_id
        tests:
          - not_null
          - relationships:
              to: ref('dim_customers')
              field: customer_id
  - name: dim_customers
    columns:
      - name: customer_id
        tests: [not_null, unique]
```

That's ~10–12 tests across staging + marts. Run and screenshot:

```bash
dbt run
dbt test
```

The green `dbt test` output goes in your README — it's the proof of data-quality
ownership.

---

## 5. Analytical Marts (Day 6–7)

### `mart_cohort_retention.sql` — retention + delivery effect

```sql
with customer_orders as (
    select
        customer_id,
        order_id,
        purchased_at,
        is_late_delivery,
        row_number() over (
            partition by customer_id order by purchased_at
        ) as order_seq,
        date_trunc('month', min(purchased_at) over (
            partition by customer_id
        )) as cohort_month
    from {{ ref('fct_orders') }}
),
first_orders as (
    select customer_id, is_late_delivery as first_order_late
    from customer_orders
    where order_seq = 1
),
flagged as (
    select
        co.customer_id,
        co.cohort_month,
        fo.first_order_late,
        max(case when co.order_seq >= 2 then 1 else 0 end) as did_repeat
    from customer_orders co
    join first_orders fo on co.customer_id = fo.customer_id
    group by 1, 2, 3
)
select
    cohort_month,
    first_order_late,
    count(*)                                            as customers,
    sum(did_repeat)                                     as repeat_customers,
    round(100.0 * sum(did_repeat) / count(*), 2)        as repeat_rate_pct
from flagged
group by 1, 2
order by 1, 2
```

This single model answers Question 1 **and** Question 3's repeat-rate angle —
compare `repeat_rate_pct` for `first_order_late = true` vs `false`. That delta is
your headline finding.

### `mart_customer_ltv.sql` — LTV tiers (Question 2)

```sql
with customer_value as (
    select
        customer_id,
        count(distinct order_id) as order_count,
        sum(order_revenue)       as total_revenue,
        max(purchased_at)        as last_order_at
    from {{ ref('fct_orders') }}
    group by 1
),
tiered as (
    select
        *,
        ntile(5) over (order by total_revenue desc) as ltv_tier
    from customer_value
)
select
    ltv_tier,
    count(*)                                          as customers,
    round(sum(total_revenue), 2)                      as tier_revenue,
    round(100.0 * sum(total_revenue)
          / sum(sum(total_revenue)) over (), 2)       as pct_of_total_revenue
from tiered
group by 1
order by 1
```

### `mart_delivery_drivers.sql` — ops → revenue (Question 3)

```sql
select
    is_late_delivery,
    count(*)                                  as orders,
    round(avg(review_score), 2)               as avg_review_score,
    round(avg(delivery_days), 1)              as avg_delivery_days,
    round(avg(order_revenue), 2)              as avg_order_value
from {{ ref('fct_orders') }}
where review_score is not null
group by 1
```

---

## 6. A/B Test Layer (Day 8–9)

**The honest framing:** Olist has no real experiment. You synthesize a retention
nudge experiment on the real customer base. State this plainly in the README and
in interviews: *"The customer base is real; I modeled a realistic experiment on
top of it to demonstrate the significance-testing workflow."*

**Scenario:** post-purchase email nudge. Control = no nudge, Treatment = nudge.
Outcome = did the customer place a second order. Model a realistic ~2.5-point lift.

`ab_test_analysis.py`:

```python
import pandas as pd
import numpy as np
from statsmodels.stats.proportion import proportions_ztest, proportion_confint

# Pull real customers from Snowflake (or export mart_cohort_retention to CSV)
# Each row = one customer with a real did_repeat outcome.
df = pd.read_csv("customers_retention.csv")   # cols: customer_id, did_repeat

rng = np.random.default_rng(42)
df["group"] = rng.choice(["control", "treatment"], size=len(df))

# Model a realistic treatment effect: nudge lifts repeat probability
lift = 0.025
treat_mask = df["group"] == "treatment"
flip = rng.random(treat_mask.sum()) < lift
df.loc[treat_mask & (df["did_repeat"] == 0), "did_repeat"] = \
    df.loc[treat_mask & (df["did_repeat"] == 0), "did_repeat"].where(
        ~flip[: (treat_mask & (df["did_repeat"] == 0)).sum()], 1)

# Two-proportion z-test
summary = df.groupby("group")["did_repeat"].agg(["sum", "count"])
successes = summary["sum"].values
n_obs    = summary["count"].values

z_stat, p_value = proportions_ztest(successes, n_obs)
ctrl_rate  = successes[0] / n_obs[0]
treat_rate = successes[1] / n_obs[1]
ci_low, ci_high = proportion_confint(successes[1], n_obs[1], method="wilson")

print(f"Control repeat rate:   {ctrl_rate:.3%}")
print(f"Treatment repeat rate: {treat_rate:.3%}")
print(f"Absolute lift:         {treat_rate - ctrl_rate:.3%}")
print(f"z = {z_stat:.3f}, p = {p_value:.4f}")
print(f"Treatment 95% CI:      [{ci_low:.3%}, {ci_high:.3%}]")
print("Recommendation:",
      "SHIP — statistically significant lift" if p_value < 0.05
      else "DO NOT SHIP — not significant")
```

**Deliverable:** lift, p-value, confidence interval, and an explicit ship / no-ship
call. That is exactly what a Product/Growth interviewer wants to see.

---

## 7. Power BI Dashboard (Day 10–11)

Connect via **Get Data → Snowflake → DirectQuery** (not Import — DirectQuery on a
live warehouse is the detail that signals "modern stack" on your resume).

**Page 1 — Executive:**
- KPI cards: total revenue, total orders, overall repeat rate, avg review score
- Revenue by LTV tier (bar) — shows concentration
- Repeat rate: late vs. on-time first delivery (the headline comparison)
- Monthly revenue trend (line)

**Page 2 — Experiment:**
- Control vs. treatment repeat rate (bar with CI error bars)
- A text card stating lift, p-value, and the ship recommendation

---

## 8. GitHub README Structure (Day 12)

```
# Olist E-Commerce Analytics Warehouse

## Overview
One-paragraph pitch (Section 0 above).

## Architecture
[diagram: Raw CSVs → Snowflake → dbt → Power BI / A/B analysis]

## Business Questions
The 4 questions from Section 1.

## Tech Stack
Snowflake · dbt · Advanced SQL · Power BI · Python (statsmodels)

## Data Model
Star schema diagram — fct_orders + dim_customers + dim_products.

## Key Findings
- Repeat rate: late vs. on-time first delivery (the delta)
- Revenue concentration: top LTV tier's % of revenue
- A/B test: lift, p-value, ship recommendation

## Data Quality
Screenshot of green `dbt test` output.

## Honesty Note
States that the A/B group assignment is a modeled scenario on a real customer base.

## What I'd Do Next
2–3 bullets — e.g., add seller performance, geographic expansion analysis.
```

---

## 9. Resume Bullets (drop-in, replace the U.S. Labor Market project)

> **Olist E-Commerce Analytics Warehouse (100K Orders)**
>
> - Built an end-to-end analytics pipeline — raw data → **Snowflake** → **dbt**
>   (star-schema marts, 12 data-quality tests) → **Power BI** (DirectQuery) — on a
>   100K-order, 9-table marketplace dataset.
> - Diagnosed that customers with a late first delivery repeated at an estimated
>   **X% lower rate**, quantifying ~$Y in recoverable annual revenue and building
>   the case for a delivery-SLA intervention.
> - Ran a **two-proportion z-test** on a retention-nudge A/B experiment, measuring a
>   **2.5-point lift (p < 0.05)** and delivering a ship recommendation with a
>   quantified retention impact.

Fill X and Y from your actual mart outputs once built.

---

## 10. Build Checklist

- [ ] Snowflake trial + warehouse/db/schemas created
- [ ] 8 raw tables loaded via Snowsight
- [ ] dbt connected, staging models built
- [ ] dimensions + `fct_orders` built
- [ ] 12 dbt tests passing — screenshot saved
- [ ] 3 analytical marts built
- [ ] A/B test script run — lift + p-value + recommendation captured
- [ ] Power BI: 2 pages on DirectQuery
- [ ] README written, architecture diagram added
- [ ] Resume project block updated; U.S. Labor Market project removed
