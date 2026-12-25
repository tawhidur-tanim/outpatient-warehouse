-- Views for the Power BI report, from April 2023 when the month-end snapshots start.
use OutpatientWarehouse;
go
if schema_id('pbi') is null exec ('create schema pbi');
go
create or alter view pbi.date as
select full_date as date, month_start, rtrim(month_name) as month, financial_year
from dw.dim_date
where full_date between '2023-04-01' and (select max(d.full_date) from dw.fact_rtt_month_end as f join dw.dim_date as d on d.date_key = f.month_end_key);
go
create or alter view pbi.specialty as
select specialty_code, specialty_name as specialty
from dw.dim_specialty as s
where exists (select 1 from dw.fact_rtt_month_end as f where f.specialty_key = s.specialty_key)
   or exists (select 1 from dw.fact_appointment as f where f.specialty_key = s.specialty_key);
go
create or alter view pbi.site as
select site_code, site_name as site
from dw.dim_site as s
where exists (select 1 from dw.fact_rtt_month_end as f where f.site_key = s.site_key)
   or exists (select 1 from dw.fact_appointment as f where f.site_key = s.site_key);
go
create or alter view pbi.waiting_list as
select d.full_date as month_end, s.specialty_code, si.site_code, f.pathway_id, p.clock_start, f.days_waited, f.last_attended,
       iif(f.needs_validation = 1, 'true', 'false') as needs_checking
from dw.fact_rtt_month_end as f
join dw.fact_rtt_pathway as p on p.pathway_id = f.pathway_id
join dw.dim_date as d on d.date_key = f.month_end_key
join dw.dim_specialty as s on s.specialty_key = f.specialty_key
join dw.dim_site as si on si.site_key = f.site_key;
go
-- counts are enough for the report, so no row for each appointment
create or alter view pbi.appointments as
select d.month_start, s.specialty_code, si.site_code, st.status_group as outcome,
       iif(f.is_first = 1, 'First', 'Follow-up') as visit_type,
       iif(f.is_telephone = 1, 'Telephone', 'Face to face') as contact_type,
       count(*) as appointments
from dw.fact_appointment as f
join dw.dim_date as d on d.date_key = f.date_key
join dw.dim_specialty as s on s.specialty_key = f.specialty_key
join dw.dim_site as si on si.site_key = f.site_key
join dw.dim_attendance_status as st on st.status_key = f.status_key
where d.full_date between (select min(date) from pbi.date) and (select max(date) from pbi.date)
group by d.month_start, s.specialty_code, si.site_code, st.status_group, f.is_first, f.is_telephone;
go
