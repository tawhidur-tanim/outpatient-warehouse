-- Power BI or Excel can read these views, or the dw tables directly as a star schema.
USE OutpatientWarehouse;
GO
CREATE OR ALTER VIEW report.rtt_month_end AS
SELECT d.full_date AS month_end, s.specialty_code, s.specialty_name,
       COUNT(*) AS open_pathways,
       SUM(IIF(f.days_waited < 18 * 7, 1, 0)) AS within_18_weeks,
       SUM(IIF(f.days_waited >= 52 * 7, 1, 0)) AS over_52_weeks,
       SUM(IIF(f.days_waited >= 65 * 7, 1, 0)) AS over_65_weeks,
       SUM(CAST(f.needs_validation AS INT)) AS needs_validation,
       SUM(IIF(f.days_waited >= 52 * 7 AND f.needs_validation = 1, 1, 0)) AS over_52_needs_validation
FROM dw.fact_rtt_month_end AS f
JOIN dw.dim_date AS d ON d.date_key = f.month_end_key
JOIN dw.dim_specialty AS s ON s.specialty_key = f.specialty_key
GROUP BY d.full_date, s.specialty_code, s.specialty_name;
GO
CREATE OR ALTER VIEW report.outpatient_monthly AS
SELECT d.month_start, si.site_code, s.specialty_code, s.specialty_name,
       SUM(IIF(st.status_group = 'Attended' AND f.is_first = 1, 1, 0)) AS first_attendances,
       SUM(IIF(st.status_group = 'Attended' AND f.is_first = 0, 1, 0)) AS follow_up_attendances,
       SUM(IIF(st.status_group = 'Attended' AND f.is_telephone = 1, 1, 0)) AS telephone_attendances,
       SUM(IIF(st.status_group = 'Did not attend', 1, 0)) AS did_not_attend,
       SUM(IIF(st.status_group = 'Patient cancelled', 1, 0)) AS patient_cancellations,
       SUM(IIF(st.status_group = 'Hospital cancelled', 1, 0)) AS hospital_cancellations
FROM dw.fact_appointment AS f
JOIN dw.dim_date AS d ON d.date_key = f.date_key
JOIN dw.dim_site AS si ON si.site_key = f.site_key
JOIN dw.dim_specialty AS s ON s.specialty_key = f.specialty_key
JOIN dw.dim_attendance_status AS st ON st.status_key = f.status_key
GROUP BY d.month_start, si.site_code, s.specialty_code, s.specialty_name;
GO
-- The working list for the validation team: latest month end, longest waits first.
CREATE OR ALTER VIEW report.validation_list AS
SELECT f.pathway_id, p.referral_id, pt.current_mrn AS mrn, s.specialty_name, si.site_name, p.clock_start,
       f.days_waited / 7 AS weeks_waited, f.last_attended
FROM dw.fact_rtt_month_end AS f
JOIN dw.fact_rtt_pathway AS p ON p.pathway_id = f.pathway_id
JOIN dw.dim_patient AS pt ON pt.patient_key = p.patient_key
JOIN dw.dim_specialty AS s ON s.specialty_key = f.specialty_key
JOIN dw.dim_site AS si ON si.site_key = f.site_key
WHERE f.needs_validation = 1 AND f.month_end_key = (SELECT MAX(month_end_key) FROM dw.fact_rtt_month_end);
GO
