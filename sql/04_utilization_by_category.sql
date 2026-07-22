-- ===========================================================================
-- 04_utilization_by_category.sql
-- ---------------------------------------------------------------------------
-- Care-management question: where does the money go, by place of service?
--
-- Spend and utilization by service category, per year, with each category's
-- share of that year's total. Useful for spotting shifts in the mix of care
-- (e.g., outpatient migration, ED over-reliance, pharmacy growth).
-- ===========================================================================

SELECT
    service_year,
    service_category,
    COUNT(*)                                            AS claims,
    COUNT(DISTINCT member_id)                           AS members_using,
    SUM(paid_amount)                                    AS total_paid,
    ROUND(AVG(paid_amount), 2)                          AS avg_paid_per_claim,
    ROUND(
        100.0 * SUM(paid_amount)
        / SUM(SUM(paid_amount)) OVER (PARTITION BY service_year), 1
    )                                                   AS pct_of_year_spend,
    ROUND(
        1.0 * COUNT(*) / COUNT(DISTINCT member_id), 2
    )                                                   AS claims_per_using_member
FROM v_claims_enriched
GROUP BY service_year, service_category
ORDER BY service_year, total_paid DESC;
