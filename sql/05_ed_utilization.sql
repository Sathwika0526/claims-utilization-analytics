-- ===========================================================================
-- 05_ed_utilization.sql
-- ---------------------------------------------------------------------------
-- Care-management question: who are the frequent ED utilizers, and what is
-- their broader profile?
--
-- Frequent ED use is a well-known, actionable signal for care management --
-- it often flags unmet primary-care needs or poorly controlled chronic
-- disease. This buckets members by annualized ED frequency and profiles each
-- band's spend and chronic burden.
-- ===========================================================================

WITH ed AS (
    SELECT
        s.member_id,
        s.member_months,
        s.ed_visits,
        s.total_paid,
        s.chronic_count,
        s.pmpm,
        -- Annualize ED visits so members with short enrollment aren't penalized.
        ROUND(12.0 * s.ed_visits / NULLIF(s.member_months, 0), 2) AS ed_visits_annualized
    FROM v_member_summary s
    WHERE s.member_months >= 6          -- need enough exposure to trust the rate
)
SELECT
    CASE
        WHEN ed_visits_annualized = 0            THEN '0  (none)'
        WHEN ed_visits_annualized < 2            THEN '1  (0-2 / yr)'
        WHEN ed_visits_annualized < 4            THEN '2  (2-4 / yr)'
        WHEN ed_visits_annualized < 6            THEN '3  (4-6 / yr)'
        ELSE                                          '4  (6+ / yr, frequent)'
    END                                                 AS ed_frequency_band,
    COUNT(*)                                            AS members,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)  AS pct_of_members,
    ROUND(AVG(ed_visits_annualized), 2)                 AS avg_ed_visits_annualized,
    ROUND(AVG(chronic_count), 2)                        AS avg_chronic_count,
    ROUND(AVG(pmpm), 2)                                 AS avg_pmpm,
    SUM(total_paid)                                     AS band_total_paid,
    ROUND(100.0 * SUM(total_paid) / SUM(SUM(total_paid)) OVER (), 1) AS pct_of_spend
FROM ed
GROUP BY ed_frequency_band
ORDER BY ed_frequency_band;
