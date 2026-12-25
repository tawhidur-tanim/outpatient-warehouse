-- Works out the main finding in the README. M-OP-03 is the list of referrals planted as lost.
USE OutpatientWarehouse;
GO
SET NOCOUNT ON;
SELECT IIF(f.days_waited >= 52 * 7, 1, 0) AS over_52_weeks,
       CAST(f.needs_validation AS INT) AS flagged,
       IIF(EXISTS (SELECT 1 FROM answers.mess_log AS m WHERE m.mess_id = 'M-OP-03' AND m.row_key = p.referral_id), 1, 0) AS lost,
       IIF(p.first_attended > '2025-09-30', 1, 0) AS first_seen_later
INTO #september
FROM dw.fact_rtt_month_end AS f
JOIN dw.fact_rtt_pathway AS p ON p.pathway_id = f.pathway_id
WHERE f.month_end_key = 20250930;

DECLARE @open INT, @flagged INT, @flagged_lost INT, @flagged_seen_later INT, @open_52 INT, @flagged_52 INT, @flagged_lost_52 INT;
SELECT @open = COUNT(*),
       @flagged = SUM(flagged),
       @flagged_lost = SUM(flagged * lost),
       @flagged_seen_later = SUM(flagged * first_seen_later),
       @open_52 = SUM(over_52_weeks),
       @flagged_52 = SUM(over_52_weeks * flagged),
       @flagged_lost_52 = SUM(over_52_weeks * flagged * lost)
FROM #september;

SELECT 'All waits' AS waits, @open AS open_pathways, @flagged AS flagged, @flagged_lost AS flagged_and_lost, @flagged_seen_later AS flagged_but_seen_later
UNION ALL
SELECT '52 weeks or more', @open_52, @flagged_52, @flagged_lost_52, NULL;

IF @open <> 4035 OR @flagged <> 855 OR @flagged_lost <> 429 OR @flagged_seen_later <> 262
   OR @open_52 <> 505 OR @flagged_52 <> 474 OR @flagged_lost_52 <> 368
    THROW 50113, 'The main finding does not match the README.', 1;
PRINT 'Passed: the main finding matches the README';
GO
