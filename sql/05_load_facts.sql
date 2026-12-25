USE OutpatientWarehouse;
GO
CREATE OR ALTER PROCEDURE etl.load_appointments @load_run_id INT
AS
BEGIN
    SET NOCOUNT ON;
    INSERT etl.rejected_row (load_run_id, table_name, row_id, reason)
    SELECT @load_run_id, 'appointments', appointment_id,
           IIF(appointment_id IS NULL, 'No appointment ID', CONCAT('Bad or out-of-range appointment date: ', appointment_datetime))
    FROM staging.appointments AS a
    WHERE appointment_id IS NULL
       OR NOT EXISTS (SELECT 1 FROM dw.dim_date AS d WHERE d.full_date = TRY_CONVERT(DATE, a.appointment_datetime));

    SELECT a.appointment_id, a.referral_id, d.date_key, b.date_key AS booked_date_key,
           TRY_CONVERT(DATE, a.cancelled_datetime) AS cancelled_date,
           COALESCE(p.patient_key, -1) AS patient_key, COALESCE(sp.specialty_key, -1) AS specialty_key,
           COALESCE(si.site_key, -1) AS site_key, COALESCE(st.status_key, -1) AS status_key,
           CAST(IIF(a.first_attendance IN ('1', '3'), 1, 0) AS BIT) AS is_first,
           CAST(IIF(a.first_attendance IN ('3', '4'), 1, 0) AS BIT) AS is_telephone,
           CAST(IIF(r.referral_source = '03', 1, 0) AS BIT) AS is_gp_referral,
           DATEDIFF(DAY, TRY_CONVERT(DATE, r.referral_received_date), d.full_date) AS days_since_referral
    INTO #new
    FROM staging.appointments AS a
    JOIN dw.dim_date AS d ON d.full_date = TRY_CONVERT(DATE, a.appointment_datetime)
    LEFT JOIN dw.dim_date AS b ON b.full_date = TRY_CONVERT(DATE, a.booked_datetime)
    LEFT JOIN dw.dim_patient AS p ON p.mrn = a.mrn AND d.full_date >= p.valid_from AND d.full_date < p.valid_to
    LEFT JOIN dw.dim_specialty AS sp ON sp.specialty_code = a.specialty_code
    LEFT JOIN dw.dim_site AS si ON si.site_code = a.site_code
    LEFT JOIN dw.dim_attendance_status AS st ON st.status_code = a.attendance_status
    LEFT JOIN staging.referrals AS r ON r.referral_id = a.referral_id
    WHERE a.appointment_id IS NOT NULL;

    DECLARE @deleted INT, @changed INT, @total INT;
    -- Delete and reinsert changed rows. A columnstore update does the same thing underneath, but slower.
    DELETE f FROM dw.fact_appointment AS f WHERE NOT EXISTS (SELECT 1 FROM #new AS n WHERE n.appointment_id = f.appointment_id);
    SET @deleted = @@ROWCOUNT;
    DELETE f FROM dw.fact_appointment AS f JOIN #new AS n ON n.appointment_id = f.appointment_id
    WHERE EXISTS (SELECT n.* EXCEPT
                  SELECT f.appointment_id, f.referral_id, f.date_key, f.booked_date_key, f.cancelled_date, f.patient_key, f.specialty_key,
                         f.site_key, f.status_key, f.is_first, f.is_telephone, f.is_gp_referral, f.days_since_referral);
    SET @changed = @@ROWCOUNT;
    INSERT dw.fact_appointment
    SELECT * FROM #new AS n WHERE NOT EXISTS (SELECT 1 FROM dw.fact_appointment AS f WHERE f.appointment_id = n.appointment_id);
    SET @total = @@ROWCOUNT;
    INSERT etl.load_step VALUES (@load_run_id, 'fact_appointment', @total - @changed, @changed, @deleted);
END;
GO
CREATE OR ALTER PROCEDURE etl.load_rtt_pathways @load_run_id INT
AS
BEGIN
    SET NOCOUNT ON;
    INSERT etl.rejected_row (load_run_id, table_name, row_id, reason)
    SELECT @load_run_id, 'referrals', referral_id,
           CASE WHEN TRY_CONVERT(DATE, rtt_period_start_date) IS NULL THEN 'Bad clock start date'
                WHEN TRY_CONVERT(DATE, rtt_period_end_date) IS NULL THEN 'Bad clock stop date'
                ELSE 'Clock stops before it starts' END
    FROM staging.referrals
    WHERE rtt_pathway_id IS NOT NULL
      AND (TRY_CONVERT(DATE, rtt_period_start_date) IS NULL
           -- TRY_CONVERT turns a bad stop date into NULL, which would look like a clock still running
           OR (rtt_period_end_date IS NOT NULL AND TRY_CONVERT(DATE, rtt_period_end_date) IS NULL)
           OR TRY_CONVERT(DATE, rtt_period_end_date) < TRY_CONVERT(DATE, rtt_period_start_date));

    SELECT f.referral_id, MIN(d.full_date) AS first_attended INTO #first
    FROM dw.fact_appointment AS f
    JOIN dw.dim_date AS d ON d.date_key = f.date_key
    JOIN dw.dim_attendance_status AS s ON s.status_key = f.status_key
    WHERE s.status_group = 'Attended' AND f.is_first = 1 AND f.referral_id IS NOT NULL
    GROUP BY f.referral_id;

    SELECT r.rtt_pathway_id AS pathway_id, r.referral_id, COALESCE(p.patient_key, -1) AS patient_key,
           COALESCE(sp.specialty_key, -1) AS specialty_key, COALESCE(si.site_key, -1) AS site_key,
           x.clock_start, x.clock_stop, fa.first_attended
    INTO #new
    FROM staging.referrals AS r
    CROSS APPLY (SELECT TRY_CONVERT(DATE, r.rtt_period_start_date) AS clock_start, TRY_CONVERT(DATE, r.rtt_period_end_date) AS clock_stop) AS x
    LEFT JOIN dw.dim_patient AS p ON p.mrn = r.mrn AND x.clock_start >= p.valid_from AND x.clock_start < p.valid_to
    LEFT JOIN dw.dim_specialty AS sp ON sp.specialty_code = r.specialty_code
    LEFT JOIN dw.dim_site AS si ON si.site_code = r.site_code
    LEFT JOIN #first AS fa ON fa.referral_id = r.referral_id
    WHERE r.rtt_pathway_id IS NOT NULL AND x.clock_start IS NOT NULL AND (r.rtt_period_end_date IS NULL OR x.clock_stop >= x.clock_start);

    DECLARE @inserted INT, @updated INT, @deleted INT;
    DELETE m FROM dw.fact_rtt_month_end AS m WHERE NOT EXISTS (SELECT 1 FROM #new AS n WHERE n.pathway_id = m.pathway_id);
    DELETE f FROM dw.fact_rtt_pathway AS f WHERE NOT EXISTS (SELECT 1 FROM #new AS n WHERE n.pathway_id = f.pathway_id);
    SET @deleted = @@ROWCOUNT;
    UPDATE f SET referral_id = n.referral_id, patient_key = n.patient_key, specialty_key = n.specialty_key, site_key = n.site_key,
                 clock_start = n.clock_start, clock_stop = n.clock_stop, first_attended = n.first_attended
    FROM dw.fact_rtt_pathway AS f JOIN #new AS n ON n.pathway_id = f.pathway_id
    WHERE EXISTS (SELECT n.referral_id, n.patient_key, n.specialty_key, n.site_key, n.clock_start, n.clock_stop, n.first_attended
                  EXCEPT SELECT f.referral_id, f.patient_key, f.specialty_key, f.site_key, f.clock_start, f.clock_stop, f.first_attended);
    SET @updated = @@ROWCOUNT;
    INSERT dw.fact_rtt_pathway (pathway_id, referral_id, patient_key, specialty_key, site_key, clock_start, clock_stop, first_attended)
    SELECT * FROM #new AS n WHERE NOT EXISTS (SELECT 1 FROM dw.fact_rtt_pathway AS f WHERE f.pathway_id = n.pathway_id);
    SET @inserted = @@ROWCOUNT;
    INSERT etl.load_step VALUES (@load_run_id, 'fact_rtt_pathway', @inserted, @updated, @deleted);
END;
GO
CREATE OR ALTER PROCEDURE etl.load_rtt_month_ends @load_run_id INT, @as_of DATE, @first_month_end DATE = '2023-04-30'
AS
BEGIN
    SET NOCOUNT ON;
    SELECT date_key, full_date INTO #month_ends FROM dw.dim_date
    WHERE is_month_end = 1 AND full_date BETWEEN @first_month_end AND @as_of;

    SELECT f.referral_id, d.full_date AS appointment_date, b.full_date AS booked_date, f.cancelled_date,
           IIF(s.status_group = 'Attended', 1, 0) AS attended
    INTO #appointments
    FROM dw.fact_appointment AS f
    JOIN dw.dim_date AS d ON d.date_key = f.date_key
    LEFT JOIN dw.dim_date AS b ON b.date_key = f.booked_date_key
    JOIN dw.dim_attendance_status AS s ON s.status_key = f.status_key
    WHERE f.referral_id IS NOT NULL;
    CREATE CLUSTERED INDEX ix ON #appointments (referral_id, appointment_date);

    WITH contact AS (
        SELECT m.date_key AS month_end_key, m.full_date AS month_end, p.pathway_id, p.specialty_key, p.site_key, p.clock_start,
               MAX(CASE WHEN x.attended = 1 AND x.appointment_date <= m.full_date THEN x.appointment_date END) AS last_attended,
               MAX(CASE WHEN x.appointment_date > m.full_date AND x.booked_date <= m.full_date
                         AND (x.cancelled_date IS NULL OR x.cancelled_date > m.full_date) THEN 1 ELSE 0 END) AS has_future_booking
        FROM #month_ends AS m
        JOIN dw.fact_rtt_pathway AS p ON p.clock_start <= m.full_date AND (p.clock_stop IS NULL OR p.clock_stop > m.full_date)
        LEFT JOIN #appointments AS x ON x.referral_id = p.referral_id
        GROUP BY m.date_key, m.full_date, p.pathway_id, p.specialty_key, p.site_key, p.clock_start
    )
    SELECT month_end_key, pathway_id, specialty_key, site_key, DATEDIFF(DAY, clock_start, month_end) AS days_waited, last_attended,
           CAST(has_future_booking AS BIT) AS has_future_booking,
           CAST(IIF(has_future_booking = 0 AND COALESCE(last_attended, clock_start) <= DATEADD(WEEK, -26, month_end), 1, 0) AS BIT)
               AS needs_validation
    INTO #new
    FROM contact;

    DECLARE @inserted INT, @updated INT, @deleted INT;
    -- A late clock stop means the pathway should come out of month ends we already loaded.
    DELETE f FROM dw.fact_rtt_month_end AS f
    WHERE f.month_end_key IN (SELECT date_key FROM #month_ends)
      AND NOT EXISTS (SELECT 1 FROM #new AS n WHERE n.month_end_key = f.month_end_key AND n.pathway_id = f.pathway_id);
    SET @deleted = @@ROWCOUNT;
    UPDATE f SET specialty_key = n.specialty_key, site_key = n.site_key, days_waited = n.days_waited, last_attended = n.last_attended,
                 has_future_booking = n.has_future_booking, needs_validation = n.needs_validation
    FROM dw.fact_rtt_month_end AS f JOIN #new AS n ON n.month_end_key = f.month_end_key AND n.pathway_id = f.pathway_id
    WHERE EXISTS (SELECT n.* EXCEPT
                  SELECT f.month_end_key, f.pathway_id, f.specialty_key, f.site_key, f.days_waited, f.last_attended,
                         f.has_future_booking, f.needs_validation);
    SET @updated = @@ROWCOUNT;
    INSERT dw.fact_rtt_month_end
    SELECT * FROM #new AS n
    WHERE NOT EXISTS (SELECT 1 FROM dw.fact_rtt_month_end AS f WHERE f.month_end_key = n.month_end_key AND f.pathway_id = n.pathway_id);
    SET @inserted = @@ROWCOUNT;
    INSERT etl.load_step VALUES (@load_run_id, 'fact_rtt_month_end', @inserted, @updated, @deleted);
END;
GO
