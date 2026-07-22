"""
Synthetic healthcare claims data generator
===========================================

Produces a de-identified, fully synthetic dataset that mirrors the shape of a
real payer claims warehouse: members, monthly eligibility spans, and medical /
pharmacy claims across a multi-year window.

Nothing here is real PHI. Cost, diagnosis, and utilization distributions are
modeled to be *directionally* realistic (right-skewed spend, a small share of
members driving most of the cost, chronic-condition cohorts with elevated
utilization) so that the downstream SQL surfaces meaningful, non-trivial
patterns.

Output: Parquet files written to ``data/`` -- patients, eligibility, claims.

Usage:
    python src/generate_synthetic_data.py --members 50000 --seed 42
"""

from __future__ import annotations

import argparse
import os
from datetime import date

import numpy as np
import pandas as pd

# --------------------------------------------------------------------------- #
# Reference data (small, illustrative code sets -- not exhaustive)
# --------------------------------------------------------------------------- #

STUDY_START = date(2022, 1, 1)
STUDY_END = date(2024, 12, 31)
N_MONTHS = 36  # Jan 2022 .. Dec 2024

PLAN_TYPES = ["HMO", "PPO", "EPO", "POS"]
LINES_OF_BUSINESS = ["Commercial", "Medicare Advantage", "Medicaid"]
SEXES = ["F", "M"]

# Service categories with their typical paid-amount profile (lognormal params).
# (mu, sigma) are on log-dollars; freq_weight is relative claim frequency.
SERVICE_CATEGORIES = {
    "Inpatient":    {"mu": 9.4, "sigma": 0.55, "freq_weight": 0.02},
    "Emergency":    {"mu": 7.4, "sigma": 0.50, "freq_weight": 0.06},
    "Outpatient":   {"mu": 6.3, "sigma": 0.70, "freq_weight": 0.22},
    "Professional": {"mu": 5.0, "sigma": 0.65, "freq_weight": 0.34},
    "Pharmacy":     {"mu": 4.2, "sigma": 0.80, "freq_weight": 0.30},
    "Behavioral":   {"mu": 5.4, "sigma": 0.60, "freq_weight": 0.06},
}

# Chronic conditions: flag prevalence + a utilization multiplier applied to a
# member's expected annual claim count. Primary ICD-10 anchors are illustrative.
CHRONIC_CONDITIONS = {
    "Diabetes":     {"prevalence": 0.11, "util_mult": 1.9, "icd10": "E11.9"},
    "CHF":          {"prevalence": 0.03, "util_mult": 3.1, "icd10": "I50.9"},
    "COPD":         {"prevalence": 0.05, "util_mult": 2.4, "icd10": "J44.9"},
    "CKD":          {"prevalence": 0.04, "util_mult": 2.7, "icd10": "N18.9"},
    "Hypertension": {"prevalence": 0.24, "util_mult": 1.4, "icd10": "I10"},
    "Asthma":       {"prevalence": 0.08, "util_mult": 1.5, "icd10": "J45.909"},
    "Depression":   {"prevalence": 0.09, "util_mult": 1.6, "icd10": "F32.9"},
}

# Non-chronic / acute diagnosis pool for "background" claims.
ACUTE_ICD10 = [
    "J06.9", "M54.5", "R51.9", "K21.9", "N39.0", "L03.90",
    "S93.401A", "R10.9", "H66.90", "B34.9", "R05.9", "Z00.00",
]


def _month_index_to_date(idx: int) -> date:
    """Map a 0-based month index into a first-of-month date."""
    year = 2022 + idx // 12
    month = idx % 12 + 1
    return date(year, month, 1)


def generate_patients(n_members: int, rng: np.random.Generator) -> pd.DataFrame:
    """Member master with demographics and chronic-condition flags."""
    member_ids = np.array([f"M{100000 + i}" for i in range(n_members)])

    # Age skewed a little older to give chronic conditions room to matter.
    ages = np.clip(rng.normal(48, 18, n_members).round().astype(int), 0, 95)
    sexes = rng.choice(SEXES, n_members, p=[0.51, 0.49])
    lob = rng.choice(LINES_OF_BUSINESS, n_members, p=[0.62, 0.23, 0.15])
    plan = rng.choice(PLAN_TYPES, n_members, p=[0.30, 0.40, 0.15, 0.15])

    df = pd.DataFrame(
        {
            "member_id": member_ids,
            "birth_year": STUDY_START.year - ages,
            "age": ages,
            "sex": sexes,
            "line_of_business": lob,
            "plan_type": plan,
            "region": rng.choice(
                ["Midwest", "Northeast", "South", "West"], n_members,
                p=[0.28, 0.22, 0.30, 0.20],
            ),
        }
    )

    # Chronic flags. Older members are more likely to carry conditions.
    age_factor = np.clip((df["age"].to_numpy() - 20) / 60, 0.05, 1.4)
    for cond, cfg in CHRONIC_CONDITIONS.items():
        p = np.clip(cfg["prevalence"] * age_factor, 0, 0.95)
        df[f"has_{cond.lower()}"] = (rng.random(n_members) < p).astype(int)

    return df


def generate_eligibility(patients: pd.DataFrame, rng: np.random.Generator) -> pd.DataFrame:
    """One row per member-month of active enrollment (span-expanded)."""
    n = len(patients)
    # Enrollment start month (0..11) and a duration in months; most members are
    # enrolled for most of the window, some churn.
    start_m = rng.integers(0, 12, n)  # most join in year 1
    duration = np.clip(rng.normal(28, 8, n).round().astype(int), 3, N_MONTHS)
    end_m = np.minimum(start_m + duration - 1, N_MONTHS - 1)

    rows = []
    member_ids = patients["member_id"].to_numpy()
    plan = patients["plan_type"].to_numpy()
    lob = patients["line_of_business"].to_numpy()
    for i in range(n):
        for m in range(start_m[i], end_m[i] + 1):
            d = _month_index_to_date(m)
            rows.append((member_ids[i], d, plan[i], lob[i]))

    elig = pd.DataFrame(
        rows, columns=["member_id", "eligibility_month", "plan_type", "line_of_business"]
    )
    elig["eligibility_month"] = pd.to_datetime(elig["eligibility_month"])
    return elig


def generate_claims(
    patients: pd.DataFrame,
    eligibility: pd.DataFrame,
    rng: np.random.Generator,
) -> pd.DataFrame:
    """Medical + pharmacy claims, only within a member's eligible months."""
    # Enrolled-month count per member drives exposure.
    exposure = eligibility.groupby("member_id").size().rename("elig_months")
    pat = patients.merge(exposure, on="member_id", how="left")
    pat["elig_months"] = pat["elig_months"].fillna(0).astype(int)

    # Base annual claim rate, scaled by chronic burden.
    util_mult = np.ones(len(pat))
    for cond, cfg in CHRONIC_CONDITIONS.items():
        util_mult += pat[f"has_{cond.lower()}"].to_numpy() * (cfg["util_mult"] - 1)

    base_annual = rng.gamma(shape=2.0, scale=3.0, size=len(pat))  # mean ~6/yr
    expected_claims = base_annual * util_mult * (pat["elig_months"].to_numpy() / 12.0)
    n_claims = rng.poisson(np.clip(expected_claims, 0, None))

    total = int(n_claims.sum())
    print(f"  generating ~{total:,} claims across {len(pat):,} members ...")

    # Pre-build per-member eligible-month arrays for date sampling.
    elig_by_member = (
        eligibility.groupby("member_id")["eligibility_month"]
        .apply(lambda s: s.to_numpy())
        .to_dict()
    )

    cat_names = np.array(list(SERVICE_CATEGORIES.keys()))
    cat_weights = np.array([c["freq_weight"] for c in SERVICE_CATEGORIES.values()])
    cat_weights = cat_weights / cat_weights.sum()

    member_ids = pat["member_id"].to_numpy()

    out_member = np.empty(total, dtype=object)
    out_date = np.empty(total, dtype="datetime64[ns]")
    out_cat = np.empty(total, dtype=object)
    out_icd = np.empty(total, dtype=object)
    out_paid = np.empty(total, dtype=float)
    out_billed = np.empty(total, dtype=float)

    chronic_cols = {c: f"has_{c.lower()}" for c in CHRONIC_CONDITIONS}
    pat_chronic = {c: pat[col].to_numpy() for c, col in chronic_cols.items()}

    cursor = 0
    for i in range(len(pat)):
        k = int(n_claims[i])
        if k == 0:
            continue
        mid = member_ids[i]
        months = elig_by_member.get(mid)
        if months is None or len(months) == 0:
            continue

        # Sample service dates uniformly across eligible months (+ day jitter).
        chosen_months = months[rng.integers(0, len(months), k)]
        day_jitter = rng.integers(0, 28, k).astype("timedelta64[D]")
        dates = chosen_months.astype("datetime64[D]") + day_jitter

        cats = rng.choice(cat_names, size=k, p=cat_weights)

        # Paid amount per category (lognormal), billed = paid * markup.
        paid = np.empty(k)
        for cat in np.unique(cats):
            mask = cats == cat
            cfg = SERVICE_CATEGORIES[cat]
            paid[mask] = rng.lognormal(cfg["mu"], cfg["sigma"], int(mask.sum()))
        billed = paid * rng.uniform(1.4, 3.2, k)

        # Diagnosis: bias toward the member's chronic anchors when present.
        member_chronics = [
            CHRONIC_CONDITIONS[c]["icd10"]
            for c in CHRONIC_CONDITIONS
            if pat_chronic[c][i] == 1
        ]
        if member_chronics and rng.random() < 0.65:
            pool = member_chronics * 3 + ACUTE_ICD10
        else:
            pool = ACUTE_ICD10
        icd = rng.choice(pool, size=k)

        sl = slice(cursor, cursor + k)
        out_member[sl] = mid
        out_date[sl] = dates
        out_cat[sl] = cats
        out_icd[sl] = icd
        out_paid[sl] = paid.round(2)
        out_billed[sl] = billed.round(2)
        cursor += k

    claims = pd.DataFrame(
        {
            "member_id": out_member[:cursor],
            "service_date": out_date[:cursor],
            "service_category": out_cat[:cursor],
            "diagnosis_code": out_icd[:cursor],
            "billed_amount": out_billed[:cursor],
            "paid_amount": out_paid[:cursor],
        }
    )
    claims.insert(0, "claim_id", [f"C{2000000 + i}" for i in range(len(claims))])
    claims["service_date"] = pd.to_datetime(claims["service_date"])
    claims["is_emergency"] = (claims["service_category"] == "Emergency").astype(int)
    claims["is_inpatient"] = (claims["service_category"] == "Inpatient").astype(int)
    return claims


def main() -> None:
    ap = argparse.ArgumentParser(description="Generate synthetic claims data.")
    ap.add_argument("--members", type=int, default=50000, help="number of members")
    ap.add_argument("--seed", type=int, default=42, help="random seed")
    ap.add_argument("--out", type=str, default="data", help="output directory")
    args = ap.parse_args()

    rng = np.random.default_rng(args.seed)
    os.makedirs(args.out, exist_ok=True)

    print(f"[1/3] members ({args.members:,}) ...")
    patients = generate_patients(args.members, rng)

    print("[2/3] eligibility spans ...")
    eligibility = generate_eligibility(patients, rng)

    print("[3/3] claims ...")
    claims = generate_claims(patients, eligibility, rng)

    patients.to_parquet(f"{args.out}/patients.parquet", index=False)
    eligibility.to_parquet(f"{args.out}/eligibility.parquet", index=False)
    claims.to_parquet(f"{args.out}/claims.parquet", index=False)

    total_paid = claims["paid_amount"].sum()
    print("\nDone.")
    print(f"  patients:    {len(patients):>10,} rows")
    print(f"  eligibility: {len(eligibility):>10,} member-months")
    print(f"  claims:      {len(claims):>10,} rows")
    print(f"  total paid:  ${total_paid:>14,.0f}")


if __name__ == "__main__":
    main()
