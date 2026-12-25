use OutpatientWarehouse;
go
create or alter procedure etl.load_appointments @load_run_id int
as
begin
    set nocount on;
    insert etl.rejected_row (load_run_id, table_name, row_id, reason)
    select @load_run_id, 'appointments', appointment_id,
           iif(appointment_id is null, 'No appointment ID', concat('Bad or out-of-range appointment date: ', appointment_datetime))
    from staging.appointments as a
    where appointment_id is null
       or not exists (select 1 from dw.dim_date as d where d.full_date = try_convert(date, a.appointment_datetime));

    select a.appointment_id, a.referral_id, d.date_key, b.date_key as booked_date_key,
           try_convert(date, a.cancelled_datetime) as cancelled_date,
           coalesce(p.patient_key, -1) as patient_key, coalesce(sp.specialty_key, -1) as specialty_key,
           coalesce(si.site_key, -1) as site_key, coalesce(st.status_key, -1) as status_key,
           cast(iif(a.first_attendance in ('1', '3'), 1, 0) as bit) as is_first,
           cast(iif(a.first_attendance in ('3', '4'), 1, 0) as bit) as is_telephone,
           cast(iif(r.referral_source = '03', 1, 0) as bit) as is_gp_referral,
           datediff(day, try_convert(date, r.referral_received_date), d.full_date) as days_since_referral
    into #new
    from staging.appointments as a
    join dw.dim_date as d on d.full_date = try_convert(date, a.appointment_datetime)
    left join dw.dim_date as b on b.full_date = try_convert(date, a.booked_datetime)
    left join dw.dim_patient as p on p.mrn = a.mrn and d.full_date >= p.valid_from and d.full_date < p.valid_to
    left join dw.dim_specialty as sp on sp.specialty_code = a.specialty_code
    left join dw.dim_site as si on si.site_code = a.site_code
    left join dw.dim_attendance_status as st on st.status_code = a.attendance_status
    left join staging.referrals as r on r.referral_id = a.referral_id
    where a.appointment_id is not null;

    declare @deleted int, @changed int, @total int;
    -- delete and reinsert changed rows, columnstore updates do that anyway
    delete f from dw.fact_appointment as f where not exists (select 1 from #new as n where n.appointment_id = f.appointment_id);
    set @deleted = @@rowcount;
    delete f from dw.fact_appointment as f join #new as n on n.appointment_id = f.appointment_id
    where exists (select n.* except
                  select f.appointment_id, f.referral_id, f.date_key, f.booked_date_key, f.cancelled_date, f.patient_key, f.specialty_key,
                         f.site_key, f.status_key, f.is_first, f.is_telephone, f.is_gp_referral, f.days_since_referral);
    set @changed = @@rowcount;
    insert dw.fact_appointment
    select * from #new as n where not exists (select 1 from dw.fact_appointment as f where f.appointment_id = n.appointment_id);
    set @total = @@rowcount;
    insert etl.load_step values (@load_run_id, 'fact_appointment', @total - @changed, @changed, @deleted);
end;
go
create or alter procedure etl.load_rtt_pathways @load_run_id int
as
begin
    set nocount on;
    insert etl.rejected_row (load_run_id, table_name, row_id, reason)
    select @load_run_id, 'referrals', referral_id,
           case when try_convert(date, rtt_period_start_date) is null then 'Bad clock start date'
                when try_convert(date, rtt_period_end_date) is null then 'Bad clock stop date'
                else 'Clock stops before it starts' end
    from staging.referrals
    where rtt_pathway_id is not null
      and (try_convert(date, rtt_period_start_date) is null
           -- try_convert turns a bad stop date into null, which would look like a clock still running
           or (rtt_period_end_date is not null and try_convert(date, rtt_period_end_date) is null)
           or try_convert(date, rtt_period_end_date) < try_convert(date, rtt_period_start_date));

    select f.referral_id, min(d.full_date) as first_attended into #first
    from dw.fact_appointment as f
    join dw.dim_date as d on d.date_key = f.date_key
    join dw.dim_attendance_status as s on s.status_key = f.status_key
    where s.status_group = 'Attended' and f.is_first = 1 and f.referral_id is not null
    group by f.referral_id;

    select r.rtt_pathway_id as pathway_id, r.referral_id, coalesce(p.patient_key, -1) as patient_key,
           coalesce(sp.specialty_key, -1) as specialty_key, coalesce(si.site_key, -1) as site_key,
           x.clock_start, x.clock_stop, fa.first_attended
    into #new
    from staging.referrals as r
    cross apply (select try_convert(date, r.rtt_period_start_date) as clock_start, try_convert(date, r.rtt_period_end_date) as clock_stop) as x
    left join dw.dim_patient as p on p.mrn = r.mrn and x.clock_start >= p.valid_from and x.clock_start < p.valid_to
    left join dw.dim_specialty as sp on sp.specialty_code = r.specialty_code
    left join dw.dim_site as si on si.site_code = r.site_code
    left join #first as fa on fa.referral_id = r.referral_id
    where r.rtt_pathway_id is not null and x.clock_start is not null and (r.rtt_period_end_date is null or x.clock_stop >= x.clock_start);

    declare @inserted int, @updated int, @deleted int;
    delete m from dw.fact_rtt_month_end as m where not exists (select 1 from #new as n where n.pathway_id = m.pathway_id);
    delete f from dw.fact_rtt_pathway as f where not exists (select 1 from #new as n where n.pathway_id = f.pathway_id);
    set @deleted = @@rowcount;
    update f set referral_id = n.referral_id, patient_key = n.patient_key, specialty_key = n.specialty_key, site_key = n.site_key,
                 clock_start = n.clock_start, clock_stop = n.clock_stop, first_attended = n.first_attended
    from dw.fact_rtt_pathway as f join #new as n on n.pathway_id = f.pathway_id
    where exists (select n.referral_id, n.patient_key, n.specialty_key, n.site_key, n.clock_start, n.clock_stop, n.first_attended
                  except select f.referral_id, f.patient_key, f.specialty_key, f.site_key, f.clock_start, f.clock_stop, f.first_attended);
    set @updated = @@rowcount;
    insert dw.fact_rtt_pathway (pathway_id, referral_id, patient_key, specialty_key, site_key, clock_start, clock_stop, first_attended)
    select * from #new as n where not exists (select 1 from dw.fact_rtt_pathway as f where f.pathway_id = n.pathway_id);
    set @inserted = @@rowcount;
    insert etl.load_step values (@load_run_id, 'fact_rtt_pathway', @inserted, @updated, @deleted);
end;
go
create or alter procedure etl.load_rtt_month_ends @load_run_id int, @as_of date, @first_month_end date = '2023-04-30'
as
begin
    set nocount on;
    select date_key, full_date into #month_ends from dw.dim_date
    where is_month_end = 1 and full_date between @first_month_end and @as_of;

    select f.referral_id, d.full_date as appointment_date, b.full_date as booked_date, f.cancelled_date,
           iif(s.status_group = 'Attended', 1, 0) as attended
    into #appointments
    from dw.fact_appointment as f
    join dw.dim_date as d on d.date_key = f.date_key
    left join dw.dim_date as b on b.date_key = f.booked_date_key
    join dw.dim_attendance_status as s on s.status_key = f.status_key
    where f.referral_id is not null;
    create clustered index ix on #appointments (referral_id, appointment_date);

    with contact as (
        select m.date_key as month_end_key, m.full_date as month_end, p.pathway_id, p.specialty_key, p.site_key, p.clock_start,
               max(case when x.attended = 1 and x.appointment_date <= m.full_date then x.appointment_date end) as last_attended,
               max(case when x.appointment_date > m.full_date and x.booked_date <= m.full_date
                         and (x.cancelled_date is null or x.cancelled_date > m.full_date) then 1 else 0 end) as has_future_booking
        from #month_ends as m
        join dw.fact_rtt_pathway as p on p.clock_start <= m.full_date and (p.clock_stop is null or p.clock_stop > m.full_date)
        left join #appointments as x on x.referral_id = p.referral_id
        group by m.date_key, m.full_date, p.pathway_id, p.specialty_key, p.site_key, p.clock_start
    )
    select month_end_key, pathway_id, specialty_key, site_key, datediff(day, clock_start, month_end) as days_waited, last_attended,
           cast(has_future_booking as bit) as has_future_booking,
           cast(iif(has_future_booking = 0 and coalesce(last_attended, clock_start) <= dateadd(week, -26, month_end), 1, 0) as bit)
               as needs_validation
    into #new
    from contact;

    declare @inserted int, @updated int, @deleted int;
    -- late clock stops: take the pathway out of month ends already loaded
    delete f from dw.fact_rtt_month_end as f
    where f.month_end_key in (select date_key from #month_ends)
      and not exists (select 1 from #new as n where n.month_end_key = f.month_end_key and n.pathway_id = f.pathway_id);
    set @deleted = @@rowcount;
    update f set specialty_key = n.specialty_key, site_key = n.site_key, days_waited = n.days_waited, last_attended = n.last_attended,
                 has_future_booking = n.has_future_booking, needs_validation = n.needs_validation
    from dw.fact_rtt_month_end as f join #new as n on n.month_end_key = f.month_end_key and n.pathway_id = f.pathway_id
    where exists (select n.* except
                  select f.month_end_key, f.pathway_id, f.specialty_key, f.site_key, f.days_waited, f.last_attended,
                         f.has_future_booking, f.needs_validation);
    set @updated = @@rowcount;
    insert dw.fact_rtt_month_end
    select * from #new as n
    where not exists (select 1 from dw.fact_rtt_month_end as f where f.month_end_key = n.month_end_key and f.pathway_id = n.pathway_id);
    set @inserted = @@rowcount;
    insert etl.load_step values (@load_run_id, 'fact_rtt_month_end', @inserted, @updated, @deleted);
end;
go
