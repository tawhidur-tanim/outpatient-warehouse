-- This edits staging and runs real loads, all inside a transaction that is rolled back at the end.
use OutpatientWarehouse;
go
set nocount on;
set xact_abort on;
declare @id int;
begin transaction;

-- Same extract again
exec etl.run_load @as_of = '2026-03-31';
set @id = (select max(load_run_id) from etl.load_run);
if exists (select 1 from etl.load_step where load_run_id = @id and inserted + updated + deleted > 0)
    throw 50101, 'A repeat load changed something.', 1;
print 'Passed: a repeat load changes nothing';

-- four changes in one load
declare @mrn varchar(20) = (select min(mrn) from staging.referrals where rtt_pathway_id is not null);
declare @old_versions int = (select count(*) from dw.dim_patient where mrn = @mrn);
declare @old_activity int = (select count(*) from dw.fact_appointment as f join dw.dim_patient as p on p.patient_key = f.patient_key where p.mrn = @mrn);
declare @pathway varchar(20) = (select top (1) pathway_id from dw.fact_rtt_month_end where month_end_key = 20260331 and days_waited > 100 order by pathway_id);
declare @bad varchar(20) = (select min(appointment_id) from staging.appointments);
declare @bad_stop varchar(20) = (select min(referral_id) from staging.referrals where rtt_pathway_id is not null and rtt_period_end_date is not null);
update staging.patients set gp_practice = 'X99999' where mrn = @mrn;
update staging.referrals set rtt_period_end_date = '2026-02-15', rtt_period_status = '30' where rtt_pathway_id = @pathway;
update staging.appointments set appointment_datetime = 'not a date' where appointment_id = @bad;
update staging.referrals set rtt_period_end_date = '31/31/2025' where referral_id = @bad_stop;

exec etl.run_load @as_of = '2026-04-01';
set @id = (select max(load_run_id) from etl.load_run);

if (select count(*) from dw.dim_patient where mrn = @mrn) <> @old_versions + 1
   or not exists (select 1 from dw.dim_patient where mrn = @mrn and is_current = 1 and gp_practice = 'X99999' and valid_from = '2026-04-01')
    throw 50102, 'The practice change did not start a new version.', 1;
if (select count(*) from dw.fact_appointment as f join dw.dim_patient as p on p.patient_key = f.patient_key
    where p.mrn = @mrn and p.gp_practice <> 'X99999') <> @old_activity
    throw 50103, 'Past appointments moved to the new practice.', 1;
print 'Passed: a new practice starts a new version and past appointments keep the old one';

if exists (select 1 from dw.fact_rtt_month_end where pathway_id = @pathway and month_end_key >= 20260228)
   or not exists (select 1 from dw.fact_rtt_month_end where pathway_id = @pathway and month_end_key = 20260131)
    throw 50104, 'The late clock stop was not applied to earlier month ends.', 1;
print 'Passed: a late clock stop corrects the month ends after it and leaves the earlier ones';

if not exists (select 1 from etl.rejected_row where load_run_id = @id and row_id = @bad)
   or exists (select 1 from dw.fact_appointment where appointment_id = @bad)
    throw 50105, 'The bad date was not rejected.', 1;
print 'Passed: a bad appointment date is rejected and logged';

if not exists (select 1 from etl.rejected_row where load_run_id = @id and row_id = @bad_stop and reason = 'Bad clock stop date')
   or exists (select 1 from dw.fact_rtt_pathway where referral_id = @bad_stop)
    throw 50112, 'The bad clock stop date was not rejected.', 1;
print 'Passed: a bad clock stop date is rejected and logged';
rollback;
go
