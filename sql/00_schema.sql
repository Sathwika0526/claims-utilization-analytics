-- ===========================================================================
-- 00_schema.sql  --  Base tables / views for the claims utilization warehouse
-- ---------------------------------------------------------------------------
-- The runner loads the three Parquet extracts into physical tables:
--   patients      -- member master + chronic-condition flags
--   eligibility   -- one row per member-month of active enrollment
--   claims        -- medical + pharmacy line-level claims
--
-- This script then builds a few reusable helper views that every downstream
-- analysis leans on. Written for DuckDB; the SELECT logic is standard SQL and
-- ports to Snowflake / Postgres / Databricks with minor date-function tweaks.
-- ===========================================================================

-- Member-months of exposure per member (denominator for PMPM & rates).
CREATE OR REPLACE VIEW v_member_exposure AS
SELECT
    member_id,
    COUNT(*)                         AS member_months,
    MIN(eligibility_month)           AS first_eligible_month,
    MAX(eligibility_month)           AS last_eligible_month
FROM eligibility
GROUP BY member_id;

-- Claims enriched with the calendar grain used across reports.
CREATE OR REPLACE VIEW v_claims_enriched AS
SELECT
    c.claim_id,
    c.member_id,
    c.service_date,
    CAST(YEAR(c.service_date) AS INTEGER)                       AS service_year,
    CAST(QUARTER(c.service_date) AS INTEGER)                    AS service_quarter,
    DATE_TRUNC('month', c.service_date)                         AS service_month,
    c.service_category,
    c.diagnosis_code,
    c.billed_amount,
    c.paid_amount,
    c.is_emergency,
    c.is_inpatient,
    p.age,
    p.sex,
    p.line_of_business,
    p.plan_type,
    p.region
FROM claims c
JOIN patients p ON p.member_id = c.member_id;

-- One tidy row per member: total spend, utilization, chronic burden.
-- This is the backbone for high-cost identification and risk stratification.
CREATE OR REPLACE VIEW v_member_summary AS
SELECT
    p.member_id,
    p.age,
    p.sex,
    p.line_of_business,
    p.plan_type,
    p.region,
    e.member_months,
    (   p.has_diabetes + p.has_chf + p.has_copd + p.has_ckd
      + p.has_hypertension + p.has_asthma + p.has_depression
    )                                                          AS chronic_count,
    COALESCE(cl.claim_count, 0)                                AS claim_count,
    COALESCE(cl.total_paid, 0)                                 AS total_paid,
    COALESCE(cl.ed_visits, 0)                                  AS ed_visits,
    COALESCE(cl.inpatient_stays, 0)                            AS inpatient_stays,
    ROUND(
        COALESCE(cl.total_paid, 0) / NULLIF(e.member_months, 0), 2
    )                                                          AS pmpm
FROM patients p
LEFT JOIN v_member_exposure e ON e.member_id = p.member_id
LEFT JOIN (
    SELECT
        member_id,
        COUNT(*)                       AS claim_count,
        SUM(paid_amount)               AS total_paid,
        SUM(is_emergency)              AS ed_visits,
        SUM(is_inpatient)              AS inpatient_stays
    FROM claims
    GROUP BY member_id
) cl ON cl.member_id = p.member_id;
