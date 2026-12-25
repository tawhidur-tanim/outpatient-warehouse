USE OutpatientWarehouse;
GO
-- The load_run row is written before the transaction starts, so a failed load still shows in the log.
CREATE OR ALTER PROCEDURE etl.run_load @as_of DATE
AS
BEGIN
    SET NOCOUNT, XACT_ABORT ON;
    DECLARE @id INT, @message NVARCHAR(2000);
    INSERT etl.load_run (as_of_date) VALUES (@as_of);
    SET @id = SCOPE_IDENTITY();
    BEGIN TRY
        IF EXISTS (SELECT 1 FROM etl.load_run WHERE status = 'Succeeded' AND as_of_date > @as_of)
            THROW 50001, 'A later date has already been loaded.', 1;
        -- Rows missing from the extract get deleted, so a cut-off file would wipe thousands of appointments.
        IF (SELECT COUNT(*) FROM staging.appointments) < 0.9 * (SELECT COUNT(*) FROM dw.fact_appointment)
            THROW 50002, 'The appointments extract is more than 10%% smaller than the warehouse. Load stopped.', 1;
        IF (SELECT COUNT(*) FROM staging.referrals WHERE rtt_pathway_id IS NOT NULL) < 0.9 * (SELECT COUNT(*) FROM dw.fact_rtt_pathway)
            THROW 50003, 'The referrals extract is more than 10%% smaller than the warehouse. Load stopped.', 1;

        BEGIN TRANSACTION;
        EXEC etl.load_dimensions     @id, @as_of;
        EXEC etl.load_appointments   @id;
        EXEC etl.load_rtt_pathways   @id;
        EXEC etl.load_rtt_month_ends @id, @as_of;

        IF (SELECT COUNT(*) FROM dw.fact_appointment) + (SELECT COUNT(*) FROM etl.rejected_row WHERE load_run_id = @id AND table_name = 'appointments')
           <> (SELECT COUNT(*) FROM staging.appointments)
            THROW 50004, 'Loaded and rejected appointments do not add up to the extract.', 1;
        COMMIT;
        UPDATE etl.load_run SET status = 'Succeeded', finished_at = SYSDATETIME() WHERE load_run_id = @id;
    END TRY
    BEGIN CATCH
        SET @message = ERROR_MESSAGE();
        IF @@TRANCOUNT > 0 ROLLBACK;
        UPDATE etl.load_run SET status = 'Failed', finished_at = SYSDATETIME(), error_message = @message WHERE load_run_id = @id;
        THROW;
    END CATCH;
END;
GO
EXEC etl.run_load @as_of = '2026-03-31';
SELECT table_name, inserted, updated, deleted FROM etl.load_step WHERE load_run_id = (SELECT MAX(load_run_id) FROM etl.load_run);
SELECT table_name, reason, COUNT(*) AS row_count FROM etl.rejected_row GROUP BY table_name, reason;
SELECT status, DATEDIFF(SECOND, started_at, finished_at) AS seconds FROM etl.load_run;
GO
