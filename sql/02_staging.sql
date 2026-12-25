-- Everything comes in as text, so a bad date gets this far and can be rejected with a reason later.
use OutpatientWarehouse;
go
drop table if exists staging.patients, staging.referrals, staging.appointments, staging.patient_events,
                     staging.specialties, staging.sites, staging.attendance_status;
create table staging.patients (
    mrn varchar(20), nhs_number varchar(20), nhs_number_status varchar(5), sex varchar(5), dob varchar(30),
    ethnicity varchar(5), gp_practice varchar(10), postcode varchar(10), registered_datetime varchar(30), date_of_death varchar(30)
);
create table staging.referrals (
    referral_id varchar(20), mrn varchar(20), referral_received_date varchar(30), referral_source varchar(5),
    specialty_code varchar(5), priority varchar(5), site_code varchar(10), rtt_pathway_id varchar(20),
    rtt_period_start_date varchar(30), rtt_period_end_date varchar(30), rtt_period_status varchar(5)
);
create table staging.appointments (
    appointment_id varchar(20), mrn varchar(20), referral_id varchar(20), site_code varchar(10), clinic_code varchar(10),
    specialty_code varchar(5), consultant_code varchar(10), appointment_datetime varchar(30), first_attendance varchar(5),
    attendance_status varchar(5), outcome varchar(5), priority varchar(5), booked_datetime varchar(30),
    cancelled_datetime varchar(30), dna_date varchar(30), staff_type varchar(5)
);
create table staging.patient_events (
    message_id varchar(60), event_type varchar(60), event_datetime varchar(60), recorded_datetime varchar(60),
    mrn varchar(60), visit_number varchar(60), site_code varchar(60), ward varchar(60), bed varchar(60),
    consultant_code varchar(60), specialty_code varchar(60), admission_method varchar(60), admission_source varchar(60),
    intended_management varchar(60), patient_class varchar(60), decision_to_admit_date varchar(60),
    discharge_method varchar(60), discharge_destination varchar(200), planned_discharge_pathway varchar(60),
    discharge_pathway varchar(60), discharge_ready_date varchar(60), prior_mrn varchar(60)
);
create table staging.specialties (
    specialty_code varchar(5), specialty_name varchar(60), ip_a varchar(10), dc_a varchar(10), op_a varchar(10),
    ip_b varchar(10), dc_b varchar(10), op_b varchar(10), elective_b_share varchar(10), emergency_share varchar(10)
);
create table staging.sites (site_code varchar(10), site_name varchar(60), has_ed varchar(5), beds varchar(10));
create table staging.attendance_status (status_code varchar(5), description varchar(120));

drop table if exists answers.mess_log, answers.rtt_incomplete, answers.op_monthly;
create table answers.mess_log (
    mess_id varchar(20), table_name varchar(60), row_key varchar(60), field varchar(60),
    original_value varchar(200), note varchar(400), mess_row varchar(20)
);
create table answers.rtt_incomplete (
    month_end date, specialty_code varchar(5), incomplete_pathways int, median_weeks decimal(6,1), p92_weeks decimal(6,1),
    within_18_weeks int, pct_within_18_weeks decimal(5,1), over_52_weeks int, over_65_weeks int
);
create table answers.op_monthly (
    month_start date, site_code varchar(10), specialty_code varchar(5), first_attendances int, follow_up_attendances int,
    telephone_attendances int, dnas int, patient_cancellations int, hospital_cancellations int,
    dna_rate_pct decimal(5,1), median_wait_gp_first_days decimal(8,1)
);
go
create or alter procedure etl.bulk_load @table sysname, @file nvarchar(200)
as
begin
    set nocount on;
    -- bulk insert can't take a variable for the file name, so this has to be dynamic.
    declare @sql nvarchar(max) = N'truncate table ' + @table + N';
        bulk insert ' + @table + N' from ' + quotename(@file, '''') + N'
        with (format = ''CSV'', firstrow = 2, rowterminator = ''0x0a'', tablock);';
    exec sys.sp_executesql @sql;
end;
go
create or alter procedure etl.load_staging
as
begin
    set nocount on;
    exec etl.bulk_load 'staging.patients',          '$(DataFolder)/layer1/pas_patients.csv';
    exec etl.bulk_load 'staging.referrals',         '$(DataFolder)/layer1/pas_referrals.csv';
    exec etl.bulk_load 'staging.appointments',      '$(DataFolder)/layer1/pas_outpatient_appointments.csv';
    exec etl.bulk_load 'staging.patient_events',    '$(DataFolder)/layer1/pas_adt_events.csv';
    exec etl.bulk_load 'staging.specialties',       '$(DataFolder)/reference/specialties.csv';
    exec etl.bulk_load 'staging.sites',             '$(DataFolder)/reference/sites.csv';
    exec etl.bulk_load 'staging.attendance_status', '$(DataFolder)/reference/attendance_status.csv';
end;
go
exec etl.load_staging;
exec etl.bulk_load 'answers.mess_log',       '$(DataFolder)/answers/mess_log.csv';
exec etl.bulk_load 'answers.rtt_incomplete', '$(DataFolder)/aggregate/rtt_incomplete.csv';
exec etl.bulk_load 'answers.op_monthly',     '$(DataFolder)/aggregate/op_monthly.csv';
select (select count(*) from staging.patients) as patients, (select count(*) from staging.referrals) as referrals,
       (select count(*) from staging.appointments) as appointments;
go
