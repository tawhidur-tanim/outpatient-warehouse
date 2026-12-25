USE OutpatientWarehouse;
GO
DROP TABLE IF EXISTS dw.fact_rtt_month_end, dw.fact_rtt_pathway, dw.fact_appointment;
-- Cancelled appointments are in here too.
CREATE TABLE dw.fact_appointment (
    appointment_id    VARCHAR(20) NOT NULL PRIMARY KEY NONCLUSTERED,
    referral_id       VARCHAR(20) NULL,
    date_key          INT     NOT NULL REFERENCES dw.dim_date,
    booked_date_key   INT     NULL     REFERENCES dw.dim_date,
    cancelled_date    DATE    NULL,
    patient_key       INT     NOT NULL REFERENCES dw.dim_patient,
    specialty_key     INT     NOT NULL REFERENCES dw.dim_specialty,
    site_key          INT     NOT NULL REFERENCES dw.dim_site,
    status_key        INT     NOT NULL REFERENCES dw.dim_attendance_status,
    is_first          BIT     NOT NULL,
    is_telephone      BIT     NOT NULL,
    is_gp_referral    BIT     NOT NULL,
    days_since_referral INT   NULL
);
CREATE CLUSTERED COLUMNSTORE INDEX cci_fact_appointment ON dw.fact_appointment;

-- RTT = referral to treatment. The row is updated when the patient is first seen and when the clock stops.
CREATE TABLE dw.fact_rtt_pathway (
    pathway_id        VARCHAR(20) NOT NULL PRIMARY KEY,
    referral_id       VARCHAR(20) NOT NULL,
    patient_key       INT  NOT NULL REFERENCES dw.dim_patient,
    specialty_key     INT  NOT NULL REFERENCES dw.dim_specialty,
    site_key          INT  NOT NULL REFERENCES dw.dim_site,
    clock_start       DATE NOT NULL,
    clock_stop        DATE NULL,
    first_attended    DATE NULL,
    days_to_first     AS DATEDIFF(DAY, clock_start, first_attended),
    days_to_stop      AS DATEDIFF(DAY, clock_start, clock_stop)
);
-- Pathways still open at each month end. Bookings made after the month end don't count.
CREATE TABLE dw.fact_rtt_month_end (
    month_end_key     INT  NOT NULL REFERENCES dw.dim_date,
    pathway_id        VARCHAR(20) NOT NULL REFERENCES dw.fact_rtt_pathway,
    specialty_key     INT  NOT NULL REFERENCES dw.dim_specialty,
    site_key          INT  NOT NULL REFERENCES dw.dim_site,
    days_waited       INT  NOT NULL,
    last_attended     DATE NULL,
    has_future_booking BIT NOT NULL,
    needs_validation  BIT  NOT NULL,   -- 26 weeks with no attendance and nothing booked
    PRIMARY KEY (month_end_key, pathway_id)
);
GO
