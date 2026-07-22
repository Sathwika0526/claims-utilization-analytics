-- ===========================================================================
-- 07_risk_stratification.sql
-- ---------------------------------------------------------------------------
-- Care-management question: how do we segment the panel into actionable risk
-- tiers for outreach?
--
-- Builds a transparent, rules-based risk score from the levers a care team can
-- actually act on -- chronic burden, ED reliance, inpatient use, and PMPM --
-- then buckets members into Low / Rising / High / Complex tiers. This is the
-- kind of stratification that feeds a care-management worklist. (A production
-- model would layer in HCC/CDPS risk adjustment; this is an interpretable
-- heuristic that stands in for it.)
-- ===========================================================================

WITH scored AS (
    SELECT
        member_id,
        line_of_business,
        age,
        chronic_count,
        ed_visits,
        inpatient_stays,
        total_paid,
        pmpm,
        member_months,
        (
              LEAST(chronic_count, 4) * 1.0                       -- comorbidity load
            + LEAST(ed_visits, 6)      * 0.8                      -- ED reliance
            + LEAST(inpatient_stays, 4) * 2.0                     -- acute events
            + CASE WHEN pmpm > 1500 THEN 3
                   WHEN pmpm > 750  THEN 2
                   WHEN pmpm > 300  THEN 1 ELSE 0 END             -- cost intensity
            + CASE WHEN age >= 65 THEN 1 ELSE 0 END               -- age
        )                                                         AS risk_score
    FROM v_member_summary
    WHERE member_months > 0
),
tiered AS (
    SELECT
        *,
        CASE
            WHEN risk_score >= 9 THEN '4-Complex'
            WHEN risk_score >= 5 THEN '3-High'
            WHEN risk_score >= 2 THEN '2-Rising'
            ELSE                      '1-Low'
        END AS risk_tier
    FROM scored
)
SELECT
    risk_tier,
    COUNT(*)                                                AS members,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)      AS pct_of_members,
    ROUND(AVG(risk_score), 2)                               AS avg_risk_score,
    ROUND(AVG(chronic_count), 2)                            AS avg_chronic_count,
    ROUND(AVG(ed_visits), 2)                                AS avg_ed_visits,
    ROUND(AVG(pmpm), 2)                                     AS avg_pmpm,
    SUM(total_paid)                                         AS tier_total_paid,
    ROUND(100.0 * SUM(total_paid) / SUM(SUM(total_paid)) OVER (), 1) AS pct_of_spend
FROM tiered
GROUP BY risk_tier
ORDER BY risk_tier DESC;
