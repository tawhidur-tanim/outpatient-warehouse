-- on_success_action 3 = go to the next step, on_fail_action 2 = stop and report failure.
USE msdb;
GO
IF EXISTS (SELECT 1 FROM dbo.sysjobs WHERE name = 'Outpatient warehouse nightly load')
    EXEC dbo.sp_delete_job @job_name = 'Outpatient warehouse nightly load';
EXEC dbo.sp_add_job @job_name = 'Outpatient warehouse nightly load';
EXEC dbo.sp_add_jobstep @job_name = 'Outpatient warehouse nightly load', @step_name = 'Load staging',
     @subsystem = 'TSQL', @database_name = 'OutpatientWarehouse', @command = 'EXEC etl.load_staging;',
     @on_success_action = 3, @on_fail_action = 2, @retry_attempts = 2, @retry_interval = 5;
-- Fixed date because the sample data stops on 31 March 2026. Live data would use yesterday.
EXEC dbo.sp_add_jobstep @job_name = 'Outpatient warehouse nightly load', @step_name = 'Run load',
     @subsystem = 'TSQL', @database_name = 'OutpatientWarehouse', @command = 'EXEC etl.run_load @as_of = ''2026-03-31'';';
EXEC dbo.sp_add_jobschedule @job_name = 'Outpatient warehouse nightly load', @name = 'Every night at 02:00',
     @freq_type = 4, @freq_interval = 1, @active_start_time = 020000;
EXEC dbo.sp_add_jobserver @job_name = 'Outpatient warehouse nightly load';
GO
