-- ===========================================================================
-- 02_care_demand_trends.sql
-- ---------------------------------------------------------------------------
-- Care-management question: is demand rising or falling, and where?
--
-- Quarterly utilization and spend, normalized per 1,000 member-months so the
-- trend is not distorted by enrollment growth. Includes a quarter-over-quarter
-- delta so care teams can spot inflection points, not just levels.
-- ===========================================================================

WITH quarterly AS (
    SELECT
        service_year,
        service_quarter,
        COUNT(DISTINCT member_id)                  AS active_members,
        COUNT(*)                                   AS claims,
        SUM(paid_amount)                           AS paid,
        SUM(is_emergency)                          AS ed_visits,
        SUM(is_inpatient)                          AS inpatient_stays
    FROM v_claims_enriched
    GROUP BY service_year, service_quarter
),
exposure AS (
    -- Member-months of enrollment that fall in each quarter (the denominator).
    SELECT
        CAST(YEAR(eligibility_month) AS INTEGER)   AS service_year,
        CAST(QUARTER(eligibility_month) AS INTEGER) AS service_quarter,
        COUNT(*)                                   AS member_months
    FROM eligibility
    GROUP BY 1, 2
)
SELECT
    q.service_year,
    q.service_quarter,
    q.active_members,
    q.claims,
    e.member_months,
    ROUND(1000.0 * q.claims      / NULLIF(e.member_months, 0), 1) AS claims_per_1k_mm,
    ROUND(1000.0 * q.ed_visits   / NULLIF(e.member_months, 0), 2) AS ed_visits_per_1k_mm,
    ROUND(q.paid / NULLIF(e.member_months, 0), 2)                 AS pmpm,
    ROUND(
        100.0 * (q.paid / NULLIF(e.member_months, 0)
        - LAG(q.paid / NULLIF(e.member_months, 0))
              OVER (ORDER BY q.service_year, q.service_quarter))
        / NULLIF(LAG(q.paid / NULLIF(e.member_months, 0))
              OVER (ORDER BY q.service_year, q.service_quarter), 0), 1
    )                                                            AS pmpm_qoq_pct_change
FROM quarterly q
JOIN exposure e
  ON e.service_year = q.service_year
 AND e.service_quarter = q.service_quarter
ORDER BY q.service_year, q.service_quarter;
