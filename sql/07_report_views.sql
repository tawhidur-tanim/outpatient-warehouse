use OutpatientWarehouse;
go
create or alter view report.rtt_month_end as
select d.full_date as month_end, s.specialty_code, s.specialty_name,
       count(*) as open_pathways,
       sum(iif(f.days_waited < 18 * 7, 1, 0)) as within_18_weeks,
       sum(iif(f.days_waited >= 52 * 7, 1, 0)) as over_52_weeks,
       sum(iif(f.days_waited >= 65 * 7, 1, 0)) as over_65_weeks,
       sum(cast(f.needs_validation as int)) as needs_validation,
       sum(iif(f.days_waited >= 52 * 7 and f.needs_validation = 1, 1, 0)) as over_52_needs_validation
from dw.fact_rtt_month_end as f
join dw.dim_date as d on d.date_key = f.month_end_key
join dw.dim_specialty as s on s.specialty_key = f.specialty_key
group by d.full_date, s.specialty_code, s.specialty_name;
go
create or alter view report.outpatient_monthly as
select d.month_start, si.site_code, s.specialty_code, s.specialty_name,
       sum(iif(st.status_group = 'Attended' and f.is_first = 1, 1, 0)) as first_attendances,
       sum(iif(st.status_group = 'Attended' and f.is_first = 0, 1, 0)) as follow_up_attendances,
       sum(iif(st.status_group = 'Attended' and f.is_telephone = 1, 1, 0)) as telephone_attendances,
       sum(iif(st.status_group = 'Did not attend', 1, 0)) as did_not_attend,
       sum(iif(st.status_group = 'Patient cancelled', 1, 0)) as patient_cancellations,
       sum(iif(st.status_group = 'Hospital cancelled', 1, 0)) as hospital_cancellations
from dw.fact_appointment as f
join dw.dim_date as d on d.date_key = f.date_key
join dw.dim_site as si on si.site_key = f.site_key
join dw.dim_specialty as s on s.specialty_key = f.specialty_key
join dw.dim_attendance_status as st on st.status_key = f.status_key
group by d.month_start, si.site_code, s.specialty_code, s.specialty_name;
go
-- pathways to check at the latest month end
create or alter view report.validation_list as
select f.pathway_id, p.referral_id, pt.current_mrn as mrn, s.specialty_name, si.site_name, p.clock_start,
       f.days_waited / 7 as weeks_waited, f.last_attended
from dw.fact_rtt_month_end as f
join dw.fact_rtt_pathway as p on p.pathway_id = f.pathway_id
join dw.dim_patient as pt on pt.patient_key = p.patient_key
join dw.dim_specialty as s on s.specialty_key = f.specialty_key
join dw.dim_site as si on si.site_key = f.site_key
where f.needs_validation = 1 and f.month_end_key = (select max(month_end_key) from dw.fact_rtt_month_end);
go
