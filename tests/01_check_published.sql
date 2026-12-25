-- The answers tables hold the monthly figures published with the data set.
use OutpatientWarehouse;
go
declare @rtt_rows int, @rtt_same int, @op_rows int, @op_same int;
select @rtt_rows = count(*),
       @rtt_same = sum(iif(r.open_pathways = a.incomplete_pathways and r.within_18_weeks = a.within_18_weeks
                           and r.over_52_weeks = a.over_52_weeks and r.over_65_weeks = a.over_65_weeks, 1, 0))
from answers.rtt_incomplete as a
full join report.rtt_month_end as r on r.month_end = a.month_end and r.specialty_code = a.specialty_code;

select @op_rows = count(*),
       @op_same = sum(iif(r.first_attendances = a.first_attendances and r.follow_up_attendances = a.follow_up_attendances
                          and r.telephone_attendances = a.telephone_attendances and r.did_not_attend = a.dnas
                          and r.patient_cancellations = a.patient_cancellations and r.hospital_cancellations = a.hospital_cancellations, 1, 0))
from answers.op_monthly as a
full join (select * from report.outpatient_monthly where month_start between '2023-04-01' and '2026-03-01') as r
       on r.month_start = a.month_start and r.site_code = a.site_code and r.specialty_code = a.specialty_code;

select @rtt_rows as rtt_rows, @rtt_same as rtt_same, @op_rows as outpatient_rows, @op_same as outpatient_same;
if @rtt_rows <> @rtt_same or @op_rows <> @op_same throw 50100, 'Warehouse does not match the published figures.', 1;
go
