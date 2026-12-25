use OutpatientWarehouse;
go
-- The load_run row is written before the transaction starts, so a failed load still shows in the log.
create or alter procedure etl.run_load @as_of date
as
begin
    set nocount, xact_abort on;
    declare @id int, @message nvarchar(2000), @bad_appointments int, @bad_referrals int;
    insert etl.load_run (as_of_date) values (@as_of);
    set @id = scope_identity();
    begin try
        if exists (select 1 from etl.load_run where status = 'Succeeded' and as_of_date > @as_of)
            throw 50001, 'A later date has already been loaded.', 1;
        -- rows missing from the extract get deleted, so catch a cut-off file here
        if (select count(*) from staging.appointments) < 0.9 * (select count(*) from dw.fact_appointment)
            throw 50002, 'The appointments extract is more than 10%% smaller than the warehouse. Load stopped.', 1;
        if (select count(*) from staging.referrals where rtt_pathway_id is not null) < 0.9 * (select count(*) from dw.fact_rtt_pathway)
            throw 50003, 'The referrals extract is more than 10%% smaller than the warehouse. Load stopped.', 1;

        begin transaction;
        exec etl.load_dimensions     @id, @as_of;
        exec etl.load_appointments   @id;
        exec etl.load_rtt_pathways   @id;
        exec etl.load_rtt_month_ends @id, @as_of;

        if (select count(*) from dw.fact_appointment) + (select count(*) from etl.rejected_row where load_run_id = @id and table_name = 'appointments')
           <> (select count(*) from staging.appointments)
            throw 50004, 'Loaded and rejected appointments do not add up to the extract.', 1;

        -- rejected rows also get deleted from the warehouse, so stop if there are a lot
        select @bad_appointments = count(case when table_name = 'appointments' then 1 end),
               @bad_referrals    = count(case when table_name = 'referrals' then 1 end)
        from etl.rejected_row where load_run_id = @id;
        if @bad_appointments > 0.01 * (select count(*) from staging.appointments)
           or @bad_referrals > 0.01 * (select count(*) from staging.referrals where rtt_pathway_id is not null)
        begin
            set @message = concat('Too many rejected rows: ', @bad_appointments, ' appointments and ', @bad_referrals, ' referrals. Load stopped.');
            throw 50005, @message, 1;
        end;
        commit;
        update etl.load_run set status = 'Succeeded', finished_at = sysdatetime() where load_run_id = @id;
    end try
    begin catch
        set @message = error_message();
        if @@trancount > 0 rollback;
        update etl.load_run set status = 'Failed', finished_at = sysdatetime(), error_message = @message where load_run_id = @id;
        throw;
    end catch;
end;
go
exec etl.run_load @as_of = '2026-03-31';
select table_name, inserted, updated, deleted from etl.load_step where load_run_id = (select max(load_run_id) from etl.load_run);
select table_name, reason, count(*) as row_count from etl.rejected_row group by table_name, reason;
select status, datediff(second, started_at, finished_at) as seconds from etl.load_run;
go
