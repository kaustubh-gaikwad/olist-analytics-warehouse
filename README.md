# Olist E-Commerce Analytics Warehouse

End-to-end analytics pipeline on a 100K-order Brazilian e-commerce marketplace. Raw CSVs → Snowflake → dbt (star schema + tests) → Power BI (DirectQuery), plus a significance-tested A/B experiment on retention behavior.

**Stack:** Snowflake · dbt · Advanced SQL · Power BI · Python (statsmodels)

---

## 📊 Dashboard

### Executive Summary

![Dashboard Page 1](data/figures/dashboard_page1_executive.png)

### A/B Test Result

![Dashboard Page 2](data/figures/dashboard_page2_experiment.png)

---

## Architecture

```mermaid
flowchart LR
    A[Olist CSVs<br/>8 tables, 100K orders] --> B[Snowflake RAW]
    B --> C[dbt staging<br/>5 views]
    C --> D[dbt marts<br/>6 tables · 17 tests]
    D --> E[Power BI<br/>DirectQuery]
    D --> F[Python<br/>A/B test]
```

| Layer | Tooling | Purpose |
| --- | --- | --- |
| Ingest | Snowsight UI loader | Load 8 CSVs into `RAW` schema |
| Transform | dbt-snowflake | Staging views + 6 marts with 17 data-quality tests |
| Serve | Power BI DirectQuery | Live executive dashboard |
| Analyze | Python · statsmodels | Two-proportion z-test for retention experiment |

---

## Business Questions

| # | Question | Deliverable | SQL Technique |
| --- | --- | --- | --- |
| 1 | What share of customers repeat, and how does first-order delivery affect it? | `mart_cohort_retention` | Window functions, date diffs |
| 2 | Which LTV tiers concentrate revenue? | `mart_customer_ltv` | `NTILE`, `RANK`, CTEs |
| 3 | Does late delivery measurably hurt review scores and repeat rate? | `mart_delivery_drivers` | Multi-table joins, `CASE` |
| 4 | Would a post-purchase retention nudge lift repeat rate enough to ship? | A/B test (notebook) | Two-proportion z-test |

---

## Key Findings

**Delivery quality gates retention.** Customers whose first order arrived late repeated at **2.50%** vs **3.04%** for on-time deliveries — a **17.8% relative drop**. 8.15% of customers experience a late first delivery, making this a high-leverage, low-cost intervention target.

**Revenue is heavily concentrated.** The top LTV quintile generates **57% of total revenue** (R$401 average customer value vs R$26 in the bottom quintile) — a 15× spread that prioritizes white-glove retention for the top tier.

**Late deliveries cascade through every downstream metric:**

- Delivery time: **2.9× longer** (31.3 days vs 10.8 days)
- Review score: **−40%** (2.57 vs 4.29)
- Repeat rate: **−17.8% relative** (2.50% vs 3.04%)

---

## A/B Test: Post-Purchase Retention Nudge

| Metric | Value |
| --- | --- |
| Sample size | 93,358 customers (50/50 split, seed=42) |
| Control repeat rate | 2.97% |
| Treatment repeat rate | 5.46% |
| Absolute lift | **+2.49 percentage points** |
| 95% CI on lift | [+2.23, +2.75] |
| Test statistic | z = 18.92 |
| p-value | < 0.001 |
| **Recommendation** | **SHIP** |

**Honesty disclosure:** The customer base, baseline repeat rates, and outcome column are real Olist data (93,358 customers, 3.00% overall repeat rate). The group assignment and modeled +2.5pp lift are synthesized — Olist has no real experimental data. The methodology, test, confidence interval, and ship/no-ship decision logic are production-realistic. This is explicitly disclosed on Page 2 of the dashboard and in the analysis notebook.

![A/B Test Result](data/figures/ab_test_result.png)

---

## Data Model

Single-fact star schema. `fct_orders` is the grain — one row per delivered order — joined many-to-one to `dim_customers` on `customer_id`. Pre-aggregated marts (`mart_customer_ltv`, `mart_delivery_drivers`, `mart_cohort_retention`) remain disconnected report tables to avoid fan-out.

![Data Model](data/figures/dashboard_data_model.png)

**Grain discipline note:** Olist's `customer_id` is a per-order session key — real customer identity requires `customer_unique_id`. Both keys are carried on `fct_orders` for flexibility; customer-level analyses (retention, LTV) use `customer_unique_id`.

---

## Data Quality

17 dbt tests, all passing. Tests cover:

- Primary key uniqueness and not-null on every fact and dim
- Referential integrity on foreign keys
- Accepted-values on enum columns (`order_status`, `is_late_delivery`)
- Custom assertions on mart grain (e.g., `mart_customer_retention_base` is unique on `customer_unique_id`)

Run locally:

```bash
dbt test
```

---

## Repo Structure

```text
olist_analytics/
├── models/
│   ├── staging/                  # 5 staging views
│   └── marts/                    # 6 marts: dim, fct, 4 analytical
├── macros/                       # Custom schema-routing macro
├── notebooks/
│   └── 02_ab_test_analysis.ipynb
├── powerbi/
│   └── olist_dashboard.pbix
├── data/figures/                 # Dashboard screenshots
└── docs/
    └── Olist_Analytics_Build_Packet.md

---

## Reproducing This Project

1. Sign up for a Snowflake trial; create `OLIST_DB` with `RAW`, `STAGING`, `MARTS` schemas.
2. Download the Brazilian E-Commerce Public Dataset by Olist from Kaggle.
3. Load 8 CSVs into `RAW` via Snowsight UI loader.
4. Clone this repo and set up the environment:

```bash
   python -m venv dbt-env
   .\dbt-env\Scripts\activate
   pip install dbt-snowflake snowflake-connector-python pandas python-dotenv statsmodels matplotlib
```

5. Copy `.env.example` to `.env` and fill in credentials.
6. Run the pipeline:

```bash
   dbt run
   dbt test
```

7. Run the A/B notebook in `notebooks/02_ab_test_analysis.ipynb`.
8. Open `powerbi/olist_dashboard.pbix` and refresh against your Snowflake.

---

## What I'd Build Next

- **Seller performance mart** — Olist's marketplace model means seller delivery quality varies; segmenting late deliveries by seller would identify which sellers gate retention most.
- **Geographic expansion analysis** — `customer_state` is in the data; cohort retention by region would isolate where the delivery-SLA intervention has the highest expected return.
- **Real experimentation framework** — replace the modeled A/B with a power analysis–driven design that pre-registers hypothesis, effect size, and stopping rule.

---

## Author

**Kaustubh Gaikwad** · M.S. Business Analytics & AI, UT Dallas (May 2026)

[LinkedIn](https://www.linkedin.com/in/kaustubhgaikwad-msba/) · [GitHub](https://github.com/kaustubh-gaikwad/)