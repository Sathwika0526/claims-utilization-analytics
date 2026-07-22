-- ===========================================================================
-- 06_pmpm_trends.sql
-- ---------------------------------------------------------------------------
-- Care-management question: how is cost-per-member trending by line of
-- business?
--
-- Per-Member-Per-Month (PMPM) is the standard normalized cost metric in payer
-- analytics. This computes monthly PMPM by line of business, with a trailing
-- 3-month moving average to smooth noise, so trend lines are read cleanly.
-- ===========================================================================

WITH monthly_paid AS (
    SELECT
        DATE_TRUNC('month', service_date) AS service_month,
        line_of_business,
        SUM(paid_amount)                  AS paid
    FROM v_claims_enriched
    GROUP BY 1, 2
),
monthly_mm AS (
    SELECT
        DATE_TRUNC('month', eligibility_month) AS service_month,
        line_of_business,
        COUNT(*)                               AS member_months
    FROM eligibility
    GROUP BY 1, 2
),
pmpm AS (
    SELECT
        p.service_month,
        p.line_of_business,
        p.paid,
        m.member_months,
        ROUND(p.paid / NULLIF(m.member_months, 0), 2) AS pmpm
    FROM monthly_paid p
    JOIN monthly_mm m
      ON m.service_month = p.service_month
     AND m.line_of_business = p.line_of_business
)
SELECT
    service_month,
    line_of_business,
    member_months,
    pmpm,
    ROUND(
        AVG(pmpm) OVER (
            PARTITION BY line_of_business
            ORDER BY service_month
            ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
        ), 2
    ) AS pmpm_3mo_moving_avg
FROM pmpm
ORDER BY line_of_business, service_month;
