-- Loads that should fail. Staging is put back after each one.
use OutpatientWarehouse;
go
set nocount on;
declare @before bigint = (select checksum_agg(checksum(appointment_id, status_key, patient_key)) from dw.fact_appointment);
declare @rows int = (select count(*) from dw.fact_appointment);
declare @pathways int = (select count(*) from dw.fact_rtt_pathway);

-- Cut-off extract: drop half the rows
select * into #kept from staging.appointments;
delete top (50) percent from staging.appointments;
begin try exec etl.run_load @as_of = '2026-03-31'; end try begin catch print concat('Stopped as expected: ', error_message()); end catch;
truncate table staging.appointments;
insert staging.appointments select * from #kept;
if (select top (1) status from etl.load_run order by load_run_id desc) <> 'Failed' throw 50106, 'The cut-off extract was loaded.', 1;

-- duplicate ID: fails after the dimensions have loaded
declare @patients int = (select count(*) from dw.dim_patient);
insert staging.patients (mrn) values ('TEST-ONLY');
insert staging.appointments select top (1) * from staging.appointments;
begin try exec etl.run_load @as_of = '2026-03-31'; end try begin catch print concat('Stopped as expected: ', error_message()); end catch;
exec etl.load_staging;
if (select top (1) status from etl.load_run order by load_run_id desc) <> 'Failed' throw 50107, 'The duplicate was loaded.', 1;
if (select count(*) from dw.dim_patient) <> @patients
   or (select count(*) from dw.fact_appointment) <> @rows
   or (select checksum_agg(checksum(appointment_id, status_key, patient_key)) from dw.fact_appointment) <> @before
    throw 50108, 'A failed load changed the warehouse.', 1;

-- every date bad but the row count is right, so the 1% check has to catch it
update staging.appointments set appointment_datetime = 'not a date';
begin try exec etl.run_load @as_of = '2026-03-31'; end try begin catch print concat('Stopped as expected: ', error_message()); end catch;
exec etl.load_staging;
if (select top (1) status from etl.load_run order by load_run_id desc) <> 'Failed' throw 50109, 'An extract full of bad appointment dates was loaded.', 1;

update staging.referrals set rtt_period_start_date = 'not a date';
begin try exec etl.run_load @as_of = '2026-03-31'; end try begin catch print concat('Stopped as expected: ', error_message()); end catch;
exec etl.load_staging;
if (select top (1) status from etl.load_run order by load_run_id desc) <> 'Failed' throw 50110, 'An extract full of bad clock starts was loaded.', 1;

if (select count(*) from dw.fact_appointment) <> @rows
   or (select checksum_agg(checksum(appointment_id, status_key, patient_key)) from dw.fact_appointment) <> @before
   or (select count(*) from dw.fact_rtt_pathway) <> @pathways
    throw 50111, 'A load with too many bad dates changed the warehouse.', 1;
print 'Passed: failed loads change nothing';
go
