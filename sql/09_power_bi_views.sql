-- Tables for the Power BI report: three dimensions and two facts, one view each.
-- They cover the three full financial years from April 2023, which is when the month-end snapshots start.
USE OutpatientWarehouse;
GO
IF SCHEMA_ID('pbi') IS NULL EXEC ('CREATE SCHEMA pbi');
GO
CREATE OR ALTER VIEW pbi.date AS
SELECT full_date AS date, month_start, RTRIM(month_name) AS month, financial_year
FROM dw.dim_date
WHERE full_date BETWEEN '2023-04-01' AND (SELECT MAX(d.full_date) FROM dw.fact_rtt_month_end AS f JOIN dw.dim_date AS d ON d.date_key = f.month_end_key);
GO
CREATE OR ALTER VIEW pbi.specialty AS
SELECT specialty_code, specialty_name AS specialty
FROM dw.dim_specialty AS s
WHERE EXISTS (SELECT 1 FROM dw.fact_rtt_month_end AS f WHERE f.specialty_key = s.specialty_key)
   OR EXISTS (SELECT 1 FROM dw.fact_appointment AS f WHERE f.specialty_key = s.specialty_key);
GO
CREATE OR ALTER VIEW pbi.site AS
SELECT site_code, site_name AS site
FROM dw.dim_site AS s
WHERE EXISTS (SELECT 1 FROM dw.fact_rtt_month_end AS f WHERE f.site_key = s.site_key)
   OR EXISTS (SELECT 1 FROM dw.fact_appointment AS f WHERE f.site_key = s.site_key);
GO
-- One row per pathway still open at each month end.
CREATE OR ALTER VIEW pbi.waiting_list AS
SELECT d.full_date AS month_end, s.specialty_code, si.site_code, f.pathway_id, p.clock_start, f.days_waited, f.last_attended,
       IIF(f.needs_validation = 1, 'true', 'false') AS needs_checking
FROM dw.fact_rtt_month_end AS f
JOIN dw.fact_rtt_pathway AS p ON p.pathway_id = f.pathway_id
JOIN dw.dim_date AS d ON d.date_key = f.month_end_key
JOIN dw.dim_specialty AS s ON s.specialty_key = f.specialty_key
JOIN dw.dim_site AS si ON si.site_key = f.site_key;
GO
-- Appointment counts by month, specialty, site, what happened and type. Row-level data isn't needed for the report.
CREATE OR ALTER VIEW pbi.appointments AS
SELECT d.month_start, s.specialty_code, si.site_code, st.status_group AS outcome,
       IIF(f.is_first = 1, 'First', 'Follow-up') AS visit_type,
       IIF(f.is_telephone = 1, 'Telephone', 'Face to face') AS contact_type,
       COUNT(*) AS appointments
FROM dw.fact_appointment AS f
JOIN dw.dim_date AS d ON d.date_key = f.date_key
JOIN dw.dim_specialty AS s ON s.specialty_key = f.specialty_key
JOIN dw.dim_site AS si ON si.site_key = f.site_key
JOIN dw.dim_attendance_status AS st ON st.status_key = f.status_key
WHERE d.full_date BETWEEN (SELECT MIN(date) FROM pbi.date) AND (SELECT MAX(date) FROM pbi.date)
GROUP BY d.month_start, s.specialty_code, si.site_code, st.status_group, f.is_first, f.is_telephone;
GO
