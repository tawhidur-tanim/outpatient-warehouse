-- Every dimension has a row with key -1, so a fact with a missing or unknown code still loads and can be counted.
USE OutpatientWarehouse;
GO
DROP TABLE IF EXISTS dw.fact_rtt_month_end, dw.fact_rtt_pathway, dw.fact_appointment;
DROP TABLE IF EXISTS dw.dim_date, dw.dim_specialty, dw.dim_site, dw.dim_attendance_status, dw.dim_patient;
CREATE TABLE dw.dim_date (
    date_key       INT         NOT NULL PRIMARY KEY,   -- yyyymmdd
    full_date      DATE        NOT NULL UNIQUE,
    month_start    DATE        NOT NULL,
    month_name     CHAR(8)     NOT NULL,               -- Apr 2026
    financial_year CHAR(7)     NOT NULL,               -- 2026/27
    day_name       VARCHAR(10) NOT NULL,
    is_weekend     BIT         NOT NULL,
    is_month_end   BIT         NOT NULL
);
CREATE TABLE dw.dim_specialty (
    specialty_key  INT IDENTITY PRIMARY KEY,
    specialty_code VARCHAR(5)  NOT NULL UNIQUE,
    specialty_name VARCHAR(60) NOT NULL
);
CREATE TABLE dw.dim_site (
    site_key  INT IDENTITY PRIMARY KEY,
    site_code VARCHAR(10) NOT NULL UNIQUE,
    site_name VARCHAR(60) NOT NULL
);
CREATE TABLE dw.dim_attendance_status (
    status_key   INT IDENTITY PRIMARY KEY,
    status_code  VARCHAR(5)   NOT NULL UNIQUE,
    description  VARCHAR(120) NOT NULL,
    status_group VARCHAR(20)  NOT NULL
);
-- One row per version of a patient. A new GP practice or postcode starts a new version, so past activity stays
-- with the practice the patient had at the time. Anything else is corrected in place.
CREATE TABLE dw.dim_patient (
    patient_key   INT IDENTITY PRIMARY KEY,
    mrn           VARCHAR(20) NOT NULL,
    current_mrn   VARCHAR(20) NOT NULL,                -- the number to count by, after record merges
    sex           VARCHAR(5)  NULL,
    date_of_birth DATE        NULL,
    ethnicity     VARCHAR(5)  NULL,
    date_of_death DATE        NULL,
    gp_practice   VARCHAR(10) NULL,
    postcode      VARCHAR(10) NULL,
    valid_from    DATE        NOT NULL,
    valid_to      DATE        NOT NULL,                -- the day the next version starts
    is_current    BIT         NOT NULL,
    UNIQUE (mrn, valid_from)
);
CREATE UNIQUE INDEX one_current_version ON dw.dim_patient (mrn) WHERE is_current = 1;
GO
SET IDENTITY_INSERT dw.dim_specialty ON;
INSERT dw.dim_specialty (specialty_key, specialty_code, specialty_name) VALUES (-1, '?', 'Unknown');
SET IDENTITY_INSERT dw.dim_specialty OFF;
SET IDENTITY_INSERT dw.dim_site ON;
INSERT dw.dim_site (site_key, site_code, site_name) VALUES (-1, '?', 'Unknown');
SET IDENTITY_INSERT dw.dim_site OFF;
SET IDENTITY_INSERT dw.dim_attendance_status ON;
INSERT dw.dim_attendance_status (status_key, status_code, description, status_group) VALUES (-1, '?', 'Unknown', 'Unknown');
SET IDENTITY_INSERT dw.dim_attendance_status OFF;
SET IDENTITY_INSERT dw.dim_patient ON;
INSERT dw.dim_patient (patient_key, mrn, current_mrn, valid_from, valid_to, is_current)
VALUES (-1, '?', '?', '1900-01-01', '9999-12-31', 1);
SET IDENTITY_INSERT dw.dim_patient OFF;

INSERT dw.dim_date (date_key, full_date, month_start, month_name, financial_year, day_name, is_weekend, is_month_end)
SELECT YEAR(d) * 10000 + MONTH(d) * 100 + DAY(d), d, DATEFROMPARTS(YEAR(d), MONTH(d), 1), FORMAT(d, 'MMM yyyy', 'en-GB'),
       CONCAT(fy, '/', RIGHT(fy + 1, 2)), DATENAME(WEEKDAY, d),
       IIF(DATENAME(WEEKDAY, d) IN ('Saturday', 'Sunday'), 1, 0), IIF(d = EOMONTH(d), 1, 0)
FROM GENERATE_SERIES(0, DATEDIFF(DAY, '2020-01-01', '2029-12-31')) AS s
CROSS APPLY (SELECT DATEADD(DAY, s.value, CAST('2020-01-01' AS DATE)) AS d) AS x
CROSS APPLY (SELECT YEAR(d) - IIF(MONTH(d) < 4, 1, 0) AS fy) AS y;
GO
CREATE OR ALTER PROCEDURE etl.load_dimensions @load_run_id INT, @as_of DATE
AS
BEGIN
    SET NOCOUNT ON;
    INSERT dw.dim_specialty (specialty_code, specialty_name)
    SELECT s.specialty_code, s.specialty_name FROM staging.specialties AS s
    WHERE NOT EXISTS (SELECT 1 FROM dw.dim_specialty AS d WHERE d.specialty_code = s.specialty_code);

    INSERT dw.dim_site (site_code, site_name)
    SELECT s.site_code, s.site_name FROM staging.sites AS s
    WHERE NOT EXISTS (SELECT 1 FROM dw.dim_site AS d WHERE d.site_code = s.site_code);

    INSERT dw.dim_attendance_status (status_code, description, status_group)
    SELECT s.status_code, s.description,
           CASE WHEN s.status_code IN ('5', '6') THEN 'Attended'
                WHEN s.status_code IN ('3', '7') THEN 'Did not attend'
                WHEN s.status_code = '2' THEN 'Patient cancelled'
                WHEN s.status_code = '4' THEN 'Hospital cancelled'
                ELSE 'Other' END
    FROM staging.attendance_status AS s
    WHERE NOT EXISTS (SELECT 1 FROM dw.dim_attendance_status AS d WHERE d.status_code = s.status_code);

    -- A merge message (A40) says which number replaced which. A replaced number can be replaced again, so follow the chain.
    WITH merges AS (
        SELECT DISTINCT prior_mrn AS old_mrn, mrn AS new_mrn FROM staging.patient_events
        WHERE event_type = 'A40' AND prior_mrn IS NOT NULL AND prior_mrn <> mrn
    ), chain AS (
        SELECT old_mrn, new_mrn, 1 AS step FROM merges
        UNION ALL
        SELECT c.old_mrn, m.new_mrn, c.step + 1 FROM chain AS c JOIN merges AS m ON m.old_mrn = c.new_mrn WHERE c.step < 10
    )
    SELECT old_mrn, new_mrn INTO #merged
    FROM (SELECT *, ROW_NUMBER() OVER (PARTITION BY old_mrn ORDER BY step DESC) AS rn FROM chain) AS x WHERE rn = 1;

    SELECT p.mrn, COALESCE(m.new_mrn, p.mrn) AS current_mrn, p.sex, TRY_CONVERT(DATE, p.dob) AS date_of_birth, p.ethnicity,
           TRY_CONVERT(DATE, p.date_of_death) AS date_of_death, p.gp_practice, p.postcode
    INTO #patients
    FROM staging.patients AS p LEFT JOIN #merged AS m ON m.old_mrn = p.mrn
    WHERE p.mrn IS NOT NULL;

    DECLARE @corrected INT, @closed INT, @new INT;

    UPDATE d SET current_mrn = p.current_mrn, sex = p.sex, date_of_birth = p.date_of_birth,
                 ethnicity = p.ethnicity, date_of_death = p.date_of_death
    FROM dw.dim_patient AS d JOIN #patients AS p ON p.mrn = d.mrn
    WHERE EXISTS (SELECT p.current_mrn, p.sex, p.date_of_birth, p.ethnicity, p.date_of_death
                  EXCEPT SELECT d.current_mrn, d.sex, d.date_of_birth, d.ethnicity, d.date_of_death);
    SET @corrected = @@ROWCOUNT;

    -- A second change on the same day replaces that day's version.
    UPDATE d SET gp_practice = p.gp_practice, postcode = p.postcode
    FROM dw.dim_patient AS d JOIN #patients AS p ON p.mrn = d.mrn
    WHERE d.is_current = 1 AND d.valid_from >= @as_of
      AND EXISTS (SELECT p.gp_practice, p.postcode EXCEPT SELECT d.gp_practice, d.postcode);
    SET @corrected += @@ROWCOUNT;

    UPDATE d SET valid_to = @as_of, is_current = 0
    FROM dw.dim_patient AS d JOIN #patients AS p ON p.mrn = d.mrn
    WHERE d.is_current = 1 AND d.valid_from < @as_of
      AND EXISTS (SELECT p.gp_practice, p.postcode EXCEPT SELECT d.gp_practice, d.postcode);
    SET @closed = @@ROWCOUNT;

    INSERT dw.dim_patient (mrn, current_mrn, sex, date_of_birth, ethnicity, date_of_death, gp_practice, postcode,
                           valid_from, valid_to, is_current)
    SELECT p.mrn, p.current_mrn, p.sex, p.date_of_birth, p.ethnicity, p.date_of_death, p.gp_practice, p.postcode,
           IIF(EXISTS (SELECT 1 FROM dw.dim_patient AS d WHERE d.mrn = p.mrn), @as_of, '1900-01-01'), '9999-12-31', 1
    FROM #patients AS p
    WHERE NOT EXISTS (SELECT 1 FROM dw.dim_patient AS d WHERE d.mrn = p.mrn AND d.is_current = 1);
    SET @new = @@ROWCOUNT;

    INSERT etl.load_step VALUES (@load_run_id, 'dim_patient', @new, @corrected + @closed, 0);
END;
GO
