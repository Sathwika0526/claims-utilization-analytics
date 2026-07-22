-- ===========================================================================
-- 03_chronic_condition_cohorts.sql
-- ---------------------------------------------------------------------------
-- Care-management question: which chronic cohorts are the highest-leverage
-- targets for care management?
--
-- Unpivots the chronic-condition flags to one row per (member, condition),
-- then rolls up cohort size, average PMPM, ED and inpatient utilization, and
-- each cohort's share of total plan spend. Cohorts overlap by design -- a
-- member with diabetes AND CHF counts in both -- which is how comorbidity
-- burden actually shows up in a panel.
-- ===========================================================================

WITH conditions AS (
    SELECT member_id, 'Diabetes'     AS condition, has_diabetes     AS flag FROM patients
    UNION ALL SELECT member_id, 'CHF',          has_chf          FROM patients
    UNION ALL SELECT member_id, 'COPD',         has_copd         FROM patients
    UNION ALL SELECT member_id, 'CKD',          has_ckd          FROM patients
    UNION ALL SELECT member_id, 'Hypertension', has_hypertension FROM patients
    UNION ALL SELECT member_id, 'Asthma',       has_asthma       FROM patients
    UNION ALL SELECT member_id, 'Depression',   has_depression   FROM patients
),
cohort AS (
    SELECT
        c.condition,
        s.member_id,
        s.total_paid,
        s.pmpm,
        s.ed_visits,
        s.inpatient_stays,
        s.chronic_count
    FROM conditions c
    JOIN v_member_summary s ON s.member_id = c.member_id
    WHERE c.flag = 1
      AND s.member_months > 0
),
plan_total AS (
    SELECT SUM(total_paid) AS grand_total FROM v_member_summary
)
SELECT
    co.condition,
    COUNT(*)                                            AS cohort_members,
    ROUND(AVG(co.pmpm), 2)                              AS avg_pmpm,
    ROUND(AVG(co.chronic_count), 2)                     AS avg_comorbidities,
    ROUND(AVG(co.ed_visits), 2)                         AS avg_ed_visits,
    ROUND(AVG(co.inpatient_stays), 3)                   AS avg_inpatient_stays,
    SUM(co.total_paid)                                  AS cohort_paid,
    ROUND(100.0 * SUM(co.total_paid) / MAX(pt.grand_total), 1) AS pct_of_plan_spend
FROM cohort co
CROSS JOIN plan_total pt
GROUP BY co.condition
ORDER BY cohort_paid DESC;
