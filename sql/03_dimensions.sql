-- Key -1 is the Unknown row. Facts with a missing or unknown code point to it.
use OutpatientWarehouse;
go
drop table if exists dw.fact_rtt_month_end, dw.fact_rtt_pathway, dw.fact_appointment;
drop table if exists dw.dim_date, dw.dim_specialty, dw.dim_site, dw.dim_attendance_status, dw.dim_patient;
create table dw.dim_date (
    date_key       int         not null primary key,   -- yyyymmdd
    full_date      date        not null unique,
    month_start    date        not null,
    month_name     char(8)     not null,               -- Apr 2026
    financial_year char(7)     not null,               -- 2026/27
    day_name       varchar(10) not null,
    is_weekend     bit         not null,
    is_month_end   bit         not null
);
create table dw.dim_specialty (
    specialty_key  int identity primary key,
    specialty_code varchar(5)  not null unique,
    specialty_name varchar(60) not null
);
create table dw.dim_site (
    site_key  int identity primary key,
    site_code varchar(10) not null unique,
    site_name varchar(60) not null
);
create table dw.dim_attendance_status (
    status_key   int identity primary key,
    status_code  varchar(5)   not null unique,
    description  varchar(120) not null,
    status_group varchar(20)  not null
);
-- new row when GP practice or postcode changes, everything else is overwritten
create table dw.dim_patient (
    patient_key   int identity primary key,
    mrn           varchar(20) not null,
    current_mrn   varchar(20) not null,                -- use this to count patients, some records were merged
    sex           varchar(5)  null,
    date_of_birth date        null,
    ethnicity     varchar(5)  null,
    date_of_death date        null,
    gp_practice   varchar(10) null,
    postcode      varchar(10) null,
    valid_from    date        not null,
    valid_to      date        not null,                -- same day the next version starts
    is_current    bit         not null,
    unique (mrn, valid_from)
);
create unique index one_current_version on dw.dim_patient (mrn) where is_current = 1;
go
set identity_insert dw.dim_specialty on;
insert dw.dim_specialty (specialty_key, specialty_code, specialty_name) values (-1, '?', 'Unknown');
set identity_insert dw.dim_specialty off;
set identity_insert dw.dim_site on;
insert dw.dim_site (site_key, site_code, site_name) values (-1, '?', 'Unknown');
set identity_insert dw.dim_site off;
set identity_insert dw.dim_attendance_status on;
insert dw.dim_attendance_status (status_key, status_code, description, status_group) values (-1, '?', 'Unknown', 'Unknown');
set identity_insert dw.dim_attendance_status off;
set identity_insert dw.dim_patient on;
insert dw.dim_patient (patient_key, mrn, current_mrn, valid_from, valid_to, is_current)
values (-1, '?', '?', '1900-01-01', '9999-12-31', 1);
set identity_insert dw.dim_patient off;

insert dw.dim_date (date_key, full_date, month_start, month_name, financial_year, day_name, is_weekend, is_month_end)
select year(d) * 10000 + month(d) * 100 + day(d), d, datefromparts(year(d), month(d), 1), format(d, 'MMM yyyy', 'en-GB'),
       concat(fy, '/', right(fy + 1, 2)), datename(weekday, d),
       iif(datename(weekday, d) in ('Saturday', 'Sunday'), 1, 0), iif(d = eomonth(d), 1, 0)
from (select top (datediff(day, '2020-01-01', '2029-12-31') + 1) row_number() over (order by (select null)) - 1 as value
      from sys.all_objects as a cross join sys.all_objects as b) as s
cross apply (select dateadd(day, s.value, cast('2020-01-01' as date)) as d) as x
cross apply (select year(d) - iif(month(d) < 4, 1, 0) as fy) as y;
go
create or alter procedure etl.load_dimensions @load_run_id int, @as_of date
as
begin
    set nocount on;
    insert dw.dim_specialty (specialty_code, specialty_name)
    select s.specialty_code, s.specialty_name from staging.specialties as s
    where not exists (select 1 from dw.dim_specialty as d where d.specialty_code = s.specialty_code);

    insert dw.dim_site (site_code, site_name)
    select s.site_code, s.site_name from staging.sites as s
    where not exists (select 1 from dw.dim_site as d where d.site_code = s.site_code);

    insert dw.dim_attendance_status (status_code, description, status_group)
    select s.status_code, s.description,
           case when s.status_code in ('5', '6') then 'Attended'
                when s.status_code in ('3', '7') then 'Did not attend'
                when s.status_code = '2' then 'Patient cancelled'
                when s.status_code = '4' then 'Hospital cancelled'
                else 'Other' end
    from staging.attendance_status as s
    where not exists (select 1 from dw.dim_attendance_status as d where d.status_code = s.status_code);

    -- A40 = merge, mrn replaces prior_mrn. Merges can chain.
    with merges as (
        select distinct prior_mrn as old_mrn, mrn as new_mrn from staging.patient_events
        where event_type = 'A40' and prior_mrn is not null and prior_mrn <> mrn
    ), chain as (
        select old_mrn, new_mrn, 1 as step from merges
        union all
        select c.old_mrn, m.new_mrn, c.step + 1 from chain as c join merges as m on m.old_mrn = c.new_mrn where c.step < 10
    )
    select old_mrn, new_mrn into #merged
    from (select *, row_number() over (partition by old_mrn order by step desc) as rn from chain) as x where rn = 1;

    select p.mrn, coalesce(m.new_mrn, p.mrn) as current_mrn, p.sex, try_convert(date, p.dob) as date_of_birth, p.ethnicity,
           try_convert(date, p.date_of_death) as date_of_death, p.gp_practice, p.postcode
    into #patients
    from staging.patients as p left join #merged as m on m.old_mrn = p.mrn
    where p.mrn is not null;

    declare @corrected int, @closed int, @new int;

    update d set current_mrn = p.current_mrn, sex = p.sex, date_of_birth = p.date_of_birth,
                 ethnicity = p.ethnicity, date_of_death = p.date_of_death
    from dw.dim_patient as d join #patients as p on p.mrn = d.mrn
    where exists (select p.current_mrn, p.sex, p.date_of_birth, p.ethnicity, p.date_of_death
                  except select d.current_mrn, d.sex, d.date_of_birth, d.ethnicity, d.date_of_death);
    set @corrected = @@rowcount;

    -- already a version from @as_of, so update it (mrn + valid_from is unique)
    update d set gp_practice = p.gp_practice, postcode = p.postcode
    from dw.dim_patient as d join #patients as p on p.mrn = d.mrn
    where d.is_current = 1 and d.valid_from >= @as_of
      and exists (select p.gp_practice, p.postcode except select d.gp_practice, d.postcode);
    set @corrected += @@rowcount;

    update d set valid_to = @as_of, is_current = 0
    from dw.dim_patient as d join #patients as p on p.mrn = d.mrn
    where d.is_current = 1 and d.valid_from < @as_of
      and exists (select p.gp_practice, p.postcode except select d.gp_practice, d.postcode);
    set @closed = @@rowcount;

    insert dw.dim_patient (mrn, current_mrn, sex, date_of_birth, ethnicity, date_of_death, gp_practice, postcode,
                           valid_from, valid_to, is_current)
    select p.mrn, p.current_mrn, p.sex, p.date_of_birth, p.ethnicity, p.date_of_death, p.gp_practice, p.postcode,
           iif(exists (select 1 from dw.dim_patient as d where d.mrn = p.mrn), @as_of, '1900-01-01'), '9999-12-31', 1
    from #patients as p
    where not exists (select 1 from dw.dim_patient as d where d.mrn = p.mrn and d.is_current = 1);
    set @new = @@rowcount;

    insert etl.load_step values (@load_run_id, 'dim_patient', @new, @corrected + @closed, 0);
end;
go
