-- figures in the README result table. M-OP-03 = referrals planted as lost
use OutpatientWarehouse;
go
set nocount on;
select iif(f.days_waited >= 52 * 7, 1, 0) as over_52_weeks,
       cast(f.needs_validation as int) as flagged,
       iif(exists (select 1 from answers.mess_log as m where m.mess_id = 'M-OP-03' and m.row_key = p.referral_id), 1, 0) as lost,
       iif(p.first_attended > '2025-09-30', 1, 0) as first_seen_later
into #september
from dw.fact_rtt_month_end as f
join dw.fact_rtt_pathway as p on p.pathway_id = f.pathway_id
where f.month_end_key = 20250930;

declare @open int, @flagged int, @flagged_lost int, @flagged_seen_later int, @open_52 int, @flagged_52 int, @flagged_lost_52 int;
select @open = count(*),
       @flagged = sum(flagged),
       @flagged_lost = sum(flagged * lost),
       @flagged_seen_later = sum(flagged * first_seen_later),
       @open_52 = sum(over_52_weeks),
       @flagged_52 = sum(over_52_weeks * flagged),
       @flagged_lost_52 = sum(over_52_weeks * flagged * lost)
from #september;

select 'All waits' as waits, @open as open_pathways, @flagged as flagged, @flagged_lost as flagged_and_lost, @flagged_seen_later as flagged_but_seen_later
union all
select '52 weeks or more', @open_52, @flagged_52, @flagged_lost_52, null;

if @open <> 4035 or @flagged <> 855 or @flagged_lost <> 429 or @flagged_seen_later <> 262
   or @open_52 <> 505 or @flagged_52 <> 474 or @flagged_lost_52 <> 368
    throw 50113, 'The main finding does not match the README.', 1;
print 'Passed: the main finding matches the README';
go
