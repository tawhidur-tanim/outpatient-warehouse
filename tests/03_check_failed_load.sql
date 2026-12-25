-- Loads that should fail. Staging is put back after each one.
USE OutpatientWarehouse;
GO
SET NOCOUNT ON;
DECLARE @before BIGINT = (SELECT CHECKSUM_AGG(CHECKSUM(appointment_id, status_key, patient_key)) FROM dw.fact_appointment);
DECLARE @rows INT = (SELECT COUNT(*) FROM dw.fact_appointment);
DECLARE @pathways INT = (SELECT COUNT(*) FROM dw.fact_rtt_pathway);

-- Cut-off extract: drop half the rows
SELECT * INTO #kept FROM staging.appointments;
DELETE TOP (50) PERCENT FROM staging.appointments;
BEGIN TRY EXEC etl.run_load @as_of = '2026-03-31'; END TRY BEGIN CATCH PRINT CONCAT('Stopped as expected: ', ERROR_MESSAGE()); END CATCH;
TRUNCATE TABLE staging.appointments;
INSERT staging.appointments SELECT * FROM #kept;
IF (SELECT TOP (1) status FROM etl.load_run ORDER BY load_run_id DESC) <> 'Failed' THROW 50106, 'The cut-off extract was loaded.', 1;

-- The duplicate ID only fails after the dimensions have loaded, so this checks they get rolled back.
DECLARE @patients INT = (SELECT COUNT(*) FROM dw.dim_patient);
INSERT staging.patients (mrn) VALUES ('TEST-ONLY');
INSERT staging.appointments SELECT TOP (1) * FROM staging.appointments;
BEGIN TRY EXEC etl.run_load @as_of = '2026-03-31'; END TRY BEGIN CATCH PRINT CONCAT('Stopped as expected: ', ERROR_MESSAGE()); END CATCH;
EXEC etl.load_staging;
IF (SELECT TOP (1) status FROM etl.load_run ORDER BY load_run_id DESC) <> 'Failed' THROW 50107, 'The duplicate was loaded.', 1;
IF (SELECT COUNT(*) FROM dw.dim_patient) <> @patients
   OR (SELECT COUNT(*) FROM dw.fact_appointment) <> @rows
   OR (SELECT CHECKSUM_AGG(CHECKSUM(appointment_id, status_key, patient_key)) FROM dw.fact_appointment) <> @before
    THROW 50108, 'A failed load changed the warehouse.', 1;

-- Every appointment date unreadable. The row count is still right, so only the rejected row check can stop this.
UPDATE staging.appointments SET appointment_datetime = 'not a date';
BEGIN TRY EXEC etl.run_load @as_of = '2026-03-31'; END TRY BEGIN CATCH PRINT CONCAT('Stopped as expected: ', ERROR_MESSAGE()); END CATCH;
EXEC etl.load_staging;
IF (SELECT TOP (1) status FROM etl.load_run ORDER BY load_run_id DESC) <> 'Failed' THROW 50109, 'An extract full of bad appointment dates was loaded.', 1;

UPDATE staging.referrals SET rtt_period_start_date = 'not a date';
BEGIN TRY EXEC etl.run_load @as_of = '2026-03-31'; END TRY BEGIN CATCH PRINT CONCAT('Stopped as expected: ', ERROR_MESSAGE()); END CATCH;
EXEC etl.load_staging;
IF (SELECT TOP (1) status FROM etl.load_run ORDER BY load_run_id DESC) <> 'Failed' THROW 50110, 'An extract full of bad clock starts was loaded.', 1;

IF (SELECT COUNT(*) FROM dw.fact_appointment) <> @rows
   OR (SELECT CHECKSUM_AGG(CHECKSUM(appointment_id, status_key, patient_key)) FROM dw.fact_appointment) <> @before
   OR (SELECT COUNT(*) FROM dw.fact_rtt_pathway) <> @pathways
    THROW 50111, 'A load with too many bad dates changed the warehouse.', 1;
PRINT 'Passed: failed loads change nothing';
GO
