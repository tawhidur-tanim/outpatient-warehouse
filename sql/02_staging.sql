-- Everything comes in as text, so a bad date gets this far and can be rejected with a reason later.
USE OutpatientWarehouse;
GO
DROP TABLE IF EXISTS staging.patients, staging.referrals, staging.appointments, staging.patient_events,
                     staging.specialties, staging.sites, staging.attendance_status;
CREATE TABLE staging.patients (
    mrn VARCHAR(20), nhs_number VARCHAR(20), nhs_number_status VARCHAR(5), sex VARCHAR(5), dob VARCHAR(30),
    ethnicity VARCHAR(5), gp_practice VARCHAR(10), postcode VARCHAR(10), registered_datetime VARCHAR(30), date_of_death VARCHAR(30)
);
CREATE TABLE staging.referrals (
    referral_id VARCHAR(20), mrn VARCHAR(20), referral_received_date VARCHAR(30), referral_source VARCHAR(5),
    specialty_code VARCHAR(5), priority VARCHAR(5), site_code VARCHAR(10), rtt_pathway_id VARCHAR(20),
    rtt_period_start_date VARCHAR(30), rtt_period_end_date VARCHAR(30), rtt_period_status VARCHAR(5)
);
CREATE TABLE staging.appointments (
    appointment_id VARCHAR(20), mrn VARCHAR(20), referral_id VARCHAR(20), site_code VARCHAR(10), clinic_code VARCHAR(10),
    specialty_code VARCHAR(5), consultant_code VARCHAR(10), appointment_datetime VARCHAR(30), first_attendance VARCHAR(5),
    attendance_status VARCHAR(5), outcome VARCHAR(5), priority VARCHAR(5), booked_datetime VARCHAR(30),
    cancelled_datetime VARCHAR(30), dna_date VARCHAR(30), staff_type VARCHAR(5)
);
CREATE TABLE staging.patient_events (
    message_id VARCHAR(60), event_type VARCHAR(60), event_datetime VARCHAR(60), recorded_datetime VARCHAR(60),
    mrn VARCHAR(60), visit_number VARCHAR(60), site_code VARCHAR(60), ward VARCHAR(60), bed VARCHAR(60),
    consultant_code VARCHAR(60), specialty_code VARCHAR(60), admission_method VARCHAR(60), admission_source VARCHAR(60),
    intended_management VARCHAR(60), patient_class VARCHAR(60), decision_to_admit_date VARCHAR(60),
    discharge_method VARCHAR(60), discharge_destination VARCHAR(200), planned_discharge_pathway VARCHAR(60),
    discharge_pathway VARCHAR(60), discharge_ready_date VARCHAR(60), prior_mrn VARCHAR(60)
);
CREATE TABLE staging.specialties (
    specialty_code VARCHAR(5), specialty_name VARCHAR(60), ip_a VARCHAR(10), dc_a VARCHAR(10), op_a VARCHAR(10),
    ip_b VARCHAR(10), dc_b VARCHAR(10), op_b VARCHAR(10), elective_b_share VARCHAR(10), emergency_share VARCHAR(10)
);
CREATE TABLE staging.sites (site_code VARCHAR(10), site_name VARCHAR(60), has_ed VARCHAR(5), beds VARCHAR(10));
CREATE TABLE staging.attendance_status (status_code VARCHAR(5), description VARCHAR(120));

DROP TABLE IF EXISTS answers.mess_log, answers.rtt_incomplete, answers.op_monthly;
CREATE TABLE answers.mess_log (
    mess_id VARCHAR(20), table_name VARCHAR(60), row_key VARCHAR(60), field VARCHAR(60),
    original_value VARCHAR(200), note VARCHAR(400), mess_row VARCHAR(20)
);
CREATE TABLE answers.rtt_incomplete (
    month_end DATE, specialty_code VARCHAR(5), incomplete_pathways INT, median_weeks DECIMAL(6,1), p92_weeks DECIMAL(6,1),
    within_18_weeks INT, pct_within_18_weeks DECIMAL(5,1), over_52_weeks INT, over_65_weeks INT
);
CREATE TABLE answers.op_monthly (
    month_start DATE, site_code VARCHAR(10), specialty_code VARCHAR(5), first_attendances INT, follow_up_attendances INT,
    telephone_attendances INT, dnas INT, patient_cancellations INT, hospital_cancellations INT,
    dna_rate_pct DECIMAL(5,1), median_wait_gp_first_days DECIMAL(8,1)
);
GO
CREATE OR ALTER PROCEDURE etl.bulk_load @table SYSNAME, @file NVARCHAR(200)
AS
BEGIN
    SET NOCOUNT ON;
    -- BULK INSERT can't take a variable for the file name, so this has to be dynamic.
    DECLARE @sql NVARCHAR(MAX) = N'TRUNCATE TABLE ' + @table + N';
        BULK INSERT ' + @table + N' FROM ' + QUOTENAME(@file, '''') + N'
        WITH (FORMAT = ''CSV'', FIRSTROW = 2, ROWTERMINATOR = ''0x0a'', TABLOCK);';
    EXEC sys.sp_executesql @sql;
END;
GO
CREATE OR ALTER PROCEDURE etl.load_staging
AS
BEGIN
    SET NOCOUNT ON;
    EXEC etl.bulk_load 'staging.patients',          '/data/layer1/pas_patients.csv';
    EXEC etl.bulk_load 'staging.referrals',         '/data/layer1/pas_referrals.csv';
    EXEC etl.bulk_load 'staging.appointments',      '/data/layer1/pas_outpatient_appointments.csv';
    EXEC etl.bulk_load 'staging.patient_events',    '/data/layer1/pas_adt_events.csv';
    EXEC etl.bulk_load 'staging.specialties',       '/data/reference/specialties.csv';
    EXEC etl.bulk_load 'staging.sites',             '/data/reference/sites.csv';
    EXEC etl.bulk_load 'staging.attendance_status', '/data/reference/attendance_status.csv';
END;
GO
EXEC etl.load_staging;
EXEC etl.bulk_load 'answers.mess_log',       '/data/answers/mess_log.csv';
EXEC etl.bulk_load 'answers.rtt_incomplete', '/data/aggregate/rtt_incomplete.csv';
EXEC etl.bulk_load 'answers.op_monthly',     '/data/aggregate/op_monthly.csv';
SELECT (SELECT COUNT(*) FROM staging.patients) AS patients, (SELECT COUNT(*) FROM staging.referrals) AS referrals,
       (SELECT COUNT(*) FROM staging.appointments) AS appointments;
GO
