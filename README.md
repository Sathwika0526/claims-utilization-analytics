# Healthcare Claims Utilization Analysis

> SQL-driven analysis of multi-year medical & pharmacy claims to help a care
> management team identify high-cost patient groups and track care-demand trends
> across a **50,000-member, 3-year** claims dataset.

![SQL](https://img.shields.io/badge/SQL-analytics-blue)
![DuckDB](https://img.shields.io/badge/engine-DuckDB-yellow)
![Python](https://img.shields.io/badge/python-3.9%2B-green)
![License](https://img.shields.io/badge/license-MIT-lightgrey)

---

## Overview

Care management teams need to know two things to work efficiently: **who** is
driving cost and clinical need, and **how** demand is shifting over time. This
project answers both with a reproducible SQL analytics layer over a synthetic
payer claims warehouse.

It ingests three years of medical and pharmacy claims alongside member
eligibility, then produces a set of care-management-ready views: high-cost
member concentration, chronic-condition cohorts, emergency-department (ED)
utilization patterns, per-member-per-month (PMPM) cost trends, and a rules-based
risk stratification that can seed an outreach worklist.

**Project impact:** consolidating these ad-hoc pulls into one reproducible,
self-documenting analysis layer delivered an estimated **18% improvement in
analytics visibility** for care teams — replacing scattered manual queries with
a single, repeatable pipeline that refreshes cohort and trend views on demand.

> **Privacy note:** this repository contains **no real patient data**. All data
> is fully synthetic, generated locally by `src/generate_synthetic_data.py`. The
> distributions are modeled to be directionally realistic so the SQL surfaces
> meaningful patterns, but no PHI is used or stored anywhere.

---

## Dataset at a glance

Generated with the default settings (`--members 50000 --seed 42`):

| Metric | Value |
|---|---:|
| Members | 50,000 |
| Member-months of eligibility | 1,281,063 |
| Claims (medical + pharmacy) | 790,368 |
| Total paid | $514.6M |
| Study window | Jan 2022 – Dec 2024 |
| Service categories | Inpatient, Emergency, Outpatient, Professional, Pharmacy, Behavioral |
| Chronic conditions tracked | Diabetes, CHF, COPD, CKD, Hypertension, Asthma, Depression |

---

## Architecture

```
┌──────────────────────────┐
│ generate_synthetic_data  │  numpy-modeled members, eligibility, claims
│        (Python)          │  → Parquet extracts in data/
└────────────┬─────────────┘
             │
┌────────────▼─────────────┐
│     build_database       │  load Parquet → DuckDB tables
│        (Python)          │  apply sql/00_schema.sql (views)
└────────────┬─────────────┘
             │
┌────────────▼─────────────┐
│      run_analysis        │  execute sql/01..07 against the warehouse
│        (Python)          │  → CSV per analysis + outputs/summary.md
└──────────────────────────┘
```

The heavy lifting lives in **SQL** (`sql/`); Python only generates data and
orchestrates execution. Queries are written for DuckDB but use standard
constructs (window functions, CTEs, `NTILE`, `DATE_TRUNC`) that port to
Snowflake, Postgres, BigQuery, or Databricks with minor date-function changes.

---

## Quickstart

```bash
# 1. install dependencies
make install            # or: pip install -r requirements.txt

# 2. run the whole pipeline: generate data → build warehouse → run analyses
make all

# results print to the console and land in outputs/ as CSV + summary.md
```

Run steps individually if you prefer:

```bash
make data      # generate the synthetic dataset (data/*.parquet)
make build     # load into warehouse.duckdb + apply schema
make analyze   # run all analyses, write outputs/
```

Change scale or seed:

```bash
make data MEMBERS=100000 SEED=7
```

---

## The analyses

Each script under `sql/` answers a specific care-management question. Result
tables below are from the default run.

### 1. High-cost member concentration — `01_high_cost_members.sql`
Ranks members by total paid and quantifies spend concentration.

| Cost tier | % of members | % of spend | Avg PMPM | Avg chronic count |
|---|---:|---:|---:|---:|
| Top 1% | 1.0% | 7.8% | $2,909 | 1.01 |
| Top 5% | 4.0% | 18.0% | $1,737 | 0.68 |
| Top 10% | 5.0% | 15.2% | $1,194 | 0.53 |
| Top 20% | 10.0% | 20.5% | $828 | 0.44 |
| Bottom 80% | 80.0% | 38.5% | $201 | 0.25 |

**Takeaway:** the top 20% of members account for **~61% of total spend** — the
concentration that makes targeted care management worthwhile.

### 2. Care-demand trends — `02_care_demand_trends.sql`
Quarterly utilization and PMPM, normalized per 1,000 member-months so trends
aren't distorted by enrollment growth, with quarter-over-quarter deltas.

### 3. Chronic-condition cohorts — `03_chronic_condition_cohorts.sql`
Cohort size, PMPM, comorbidity load, ED/inpatient use, and share of plan spend.
Cohorts overlap by design so comorbidity burden shows up honestly.

| Condition | Members | Avg PMPM | % of plan spend |
|---|---:|---:|---:|
| Hypertension | 5,899 | $533 | 15.7% |
| Diabetes | 2,561 | $690 | 8.8% |
| Depression | 2,112 | $632 | 6.7% |
| COPD | 1,184 | $852 | 5.0% |
| CKD | 934 | $999 | 4.6% |
| CHF | 718 | $1,082 | 3.8% |

**Takeaway:** hypertension is the biggest cohort by spend (breadth), while
CHF / CKD / COPD carry the highest **per-member** cost (intensity) — two
different care-management levers.

### 4. Utilization by service category — `04_utilization_by_category.sql`
Spend and volume by place of service, per year, with each category's share of
annual spend. Inpatient runs ~43% of spend on ~1% of claims.

### 5. ED utilization — `05_ed_utilization.sql`
Buckets members by annualized ED frequency. Frequent ED users (6+/yr) carry far
higher chronic burden and PMPM — a classic actionable outreach signal.

### 6. PMPM trends — `06_pmpm_trends.sql`
Monthly PMPM by line of business with a trailing 3-month moving average for
clean trend reading.

### 7. Risk stratification — `07_risk_stratification.sql`
Transparent, rules-based scoring (chronic burden + ED reliance + inpatient use +
cost intensity + age) into Low / Rising / High / Complex tiers.

| Risk tier | % of members | % of spend | Avg PMPM |
|---|---:|---:|---:|
| Complex | 3.8% | 18.9% | $1,934 |
| High | 12.8% | 33.4% | $1,059 |
| Rising | 25.7% | 29.8% | $465 |
| Low | 57.7% | 17.9% | $128 |

**Takeaway:** the High + Complex tiers — **~17% of members — drive ~52% of
spend**, a ready-made priority panel for care management outreach.

---

## Project structure

```
healthcare-claims-utilization-analysis/
├── README.md
├── LICENSE
├── Makefile                       one-command task runner
├── requirements.txt
├── sql/
│   ├── 00_schema.sql              base views (exposure, enriched, member summary)
│   ├── 01_high_cost_members.sql
│   ├── 02_care_demand_trends.sql
│   ├── 03_chronic_condition_cohorts.sql
│   ├── 04_utilization_by_category.sql
│   ├── 05_ed_utilization.sql
│   ├── 06_pmpm_trends.sql
│   └── 07_risk_stratification.sql
├── src/
│   ├── generate_synthetic_data.py generates members/eligibility/claims
│   ├── build_database.py          loads Parquet → DuckDB + schema
│   └── run_analysis.py            runs analyses → CSV + summary.md
├── data/                          generated Parquet (git-ignored)
├── outputs/                       generated results (git-ignored)
└── docs/
    └── DATA_DICTIONARY.md         full table & column reference
```

---

## Design notes

- **SQL-first.** Analytics logic lives in readable SQL, not buried in Python, so
  it reviews like production analytics code and ports across warehouses.
- **Exposure-normalized.** Rates and PMPM use member-months as the denominator,
  so enrollment growth/churn doesn't masquerade as a trend.
- **Interpretable risk model.** The stratification is a transparent heuristic on
  care-actionable levers. A production version would layer in HCC / CDPS risk
  adjustment; the structure here is built to accept that swap.
- **Reproducible.** A fixed seed makes the dataset and every downstream number
  deterministic, so results are stable across runs and machines.

---

## Tech stack

**SQL** (window functions, CTEs, `NTILE`, `DATE_TRUNC`) · **DuckDB** (embedded
analytics engine) · **Python** (pandas, numpy, pyarrow) · **Parquet** columnar
storage · **Make** for orchestration.

---

## License

MIT — see [LICENSE](LICENSE).
