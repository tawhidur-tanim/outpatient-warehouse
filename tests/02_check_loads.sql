-- This edits staging and runs real loads, all inside a transaction that is rolled back at the end.
USE OutpatientWarehouse;
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;
DECLARE @id INT;
BEGIN TRANSACTION;

-- Same extract again
EXEC etl.run_load @as_of = '2026-03-31';
SET @id = (SELECT MAX(load_run_id) FROM etl.load_run);
IF EXISTS (SELECT 1 FROM etl.load_step WHERE load_run_id = @id AND inserted + updated + deleted > 0)
    THROW 50101, 'A repeat load changed something.', 1;
PRINT 'Passed: a repeat load changes nothing';

-- Set up a practice change, a late clock stop, a bad appointment date and a bad clock stop date, then load them together
DECLARE @mrn VARCHAR(20) = (SELECT MIN(mrn) FROM staging.referrals WHERE rtt_pathway_id IS NOT NULL);
DECLARE @old_versions INT = (SELECT COUNT(*) FROM dw.dim_patient WHERE mrn = @mrn);
DECLARE @old_activity INT = (SELECT COUNT(*) FROM dw.fact_appointment AS f JOIN dw.dim_patient AS p ON p.patient_key = f.patient_key WHERE p.mrn = @mrn);
DECLARE @pathway VARCHAR(20) = (SELECT TOP (1) pathway_id FROM dw.fact_rtt_month_end WHERE month_end_key = 20260331 AND days_waited > 100 ORDER BY pathway_id);
DECLARE @bad VARCHAR(20) = (SELECT MIN(appointment_id) FROM staging.appointments);
DECLARE @bad_stop VARCHAR(20) = (SELECT MIN(referral_id) FROM staging.referrals WHERE rtt_pathway_id IS NOT NULL AND rtt_period_end_date IS NOT NULL);
UPDATE staging.patients SET gp_practice = 'X99999' WHERE mrn = @mrn;
UPDATE staging.referrals SET rtt_period_end_date = '2026-02-15', rtt_period_status = '30' WHERE rtt_pathway_id = @pathway;
UPDATE staging.appointments SET appointment_datetime = 'not a date' WHERE appointment_id = @bad;
UPDATE staging.referrals SET rtt_period_end_date = '31/31/2025' WHERE referral_id = @bad_stop;

EXEC etl.run_load @as_of = '2026-04-01';
SET @id = (SELECT MAX(load_run_id) FROM etl.load_run);

IF (SELECT COUNT(*) FROM dw.dim_patient WHERE mrn = @mrn) <> @old_versions + 1
   OR NOT EXISTS (SELECT 1 FROM dw.dim_patient WHERE mrn = @mrn AND is_current = 1 AND gp_practice = 'X99999' AND valid_from = '2026-04-01')
    THROW 50102, 'The practice change did not start a new version.', 1;
IF (SELECT COUNT(*) FROM dw.fact_appointment AS f JOIN dw.dim_patient AS p ON p.patient_key = f.patient_key
    WHERE p.mrn = @mrn AND p.gp_practice <> 'X99999') <> @old_activity
    THROW 50103, 'Past appointments moved to the new practice.', 1;
PRINT 'Passed: a new practice starts a new version and past appointments keep the old one';

IF EXISTS (SELECT 1 FROM dw.fact_rtt_month_end WHERE pathway_id = @pathway AND month_end_key >= 20260228)
   OR NOT EXISTS (SELECT 1 FROM dw.fact_rtt_month_end WHERE pathway_id = @pathway AND month_end_key = 20260131)
    THROW 50104, 'The late clock stop was not applied to earlier month ends.', 1;
PRINT 'Passed: a late clock stop corrects the month ends after it and leaves the earlier ones';

IF NOT EXISTS (SELECT 1 FROM etl.rejected_row WHERE load_run_id = @id AND row_id = @bad)
   OR EXISTS (SELECT 1 FROM dw.fact_appointment WHERE appointment_id = @bad)
    THROW 50105, 'The bad date was not rejected.', 1;
PRINT 'Passed: a bad appointment date is rejected and logged';

IF NOT EXISTS (SELECT 1 FROM etl.rejected_row WHERE load_run_id = @id AND row_id = @bad_stop AND reason = 'Bad clock stop date')
   OR EXISTS (SELECT 1 FROM dw.fact_rtt_pathway WHERE referral_id = @bad_stop)
    THROW 50112, 'The bad clock stop date was not rejected.', 1;
PRINT 'Passed: a bad clock stop date is rejected and logged';
ROLLBACK;
GO
