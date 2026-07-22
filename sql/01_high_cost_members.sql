-- ===========================================================================
-- 01_high_cost_members.sql
-- ---------------------------------------------------------------------------
-- Care-management question: WHO drives spend, and how concentrated is it?
--
-- Ranks members by total paid, assigns spend percentiles, and quantifies the
-- classic "small group of members, large share of cost" concentration that
-- care teams use to size and target outreach panels.
-- ===========================================================================

WITH ranked AS (
    SELECT
        member_id,
        line_of_business,
        chronic_count,
        member_months,
        claim_count,
        ed_visits,
        inpatient_stays,
        total_paid,
        pmpm,
        NTILE(100) OVER (ORDER BY total_paid)              AS spend_percentile,
        SUM(total_paid) OVER ()                            AS grand_total_paid,
        SUM(total_paid) OVER (ORDER BY total_paid DESC
                              ROWS UNBOUNDED PRECEDING)     AS running_paid_desc,
        COUNT(*)        OVER ()                             AS total_members,
        ROW_NUMBER()    OVER (ORDER BY total_paid DESC)     AS spend_rank
    FROM v_member_summary
    WHERE member_months > 0
)
SELECT
    CASE
        WHEN spend_percentile >= 100 THEN 'Top 1%'
        WHEN spend_percentile >= 96  THEN 'Top 5%'
        WHEN spend_percentile >= 91  THEN 'Top 10%'
        WHEN spend_percentile >= 81  THEN 'Top 20%'
        ELSE 'Bottom 80%'
    END                                                     AS cost_tier,
    COUNT(*)                                                AS members,
    ROUND(100.0 * COUNT(*) / MAX(total_members), 1)         AS pct_of_members,
    SUM(total_paid)                                         AS tier_paid,
    ROUND(100.0 * SUM(total_paid) / MAX(grand_total_paid), 1) AS pct_of_spend,
    ROUND(AVG(pmpm), 2)                                     AS avg_pmpm,
    ROUND(AVG(chronic_count), 2)                            AS avg_chronic_count,
    ROUND(AVG(ed_visits), 2)                                AS avg_ed_visits,
    ROUND(AVG(inpatient_stays), 3)                          AS avg_inpatient_stays
FROM ranked
GROUP BY cost_tier
ORDER BY MIN(spend_rank);
