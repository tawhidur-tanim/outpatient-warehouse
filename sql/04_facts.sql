use OutpatientWarehouse;
go
drop table if exists dw.fact_rtt_month_end, dw.fact_rtt_pathway, dw.fact_appointment;
-- includes cancelled appointments
create table dw.fact_appointment (
    appointment_id    varchar(20) not null primary key nonclustered,
    referral_id       varchar(20) null,
    date_key          int     not null references dw.dim_date,
    booked_date_key   int     null     references dw.dim_date,
    cancelled_date    date    null,
    patient_key       int     not null references dw.dim_patient,
    specialty_key     int     not null references dw.dim_specialty,
    site_key          int     not null references dw.dim_site,
    status_key        int     not null references dw.dim_attendance_status,
    is_first          bit     not null,
    is_telephone      bit     not null,
    is_gp_referral    bit     not null,
    days_since_referral int   null
);
create clustered columnstore index cci_fact_appointment on dw.fact_appointment;

-- RTT = referral to treatment, one row per pathway
create table dw.fact_rtt_pathway (
    pathway_id        varchar(20) not null primary key,
    referral_id       varchar(20) not null,
    patient_key       int  not null references dw.dim_patient,
    specialty_key     int  not null references dw.dim_specialty,
    site_key          int  not null references dw.dim_site,
    clock_start       date not null,
    clock_stop        date null,
    first_attended    date null,
    days_to_first     as datediff(day, clock_start, first_attended),
    days_to_stop      as datediff(day, clock_start, clock_stop)
);
-- Pathways still open at each month end. Bookings made after the month end don't count.
create table dw.fact_rtt_month_end (
    month_end_key     int  not null references dw.dim_date,
    pathway_id        varchar(20) not null references dw.fact_rtt_pathway,
    specialty_key     int  not null references dw.dim_specialty,
    site_key          int  not null references dw.dim_site,
    days_waited       int  not null,
    last_attended     date null,
    has_future_booking bit not null,
    needs_validation  bit  not null,   -- 26 weeks with no attendance and nothing booked
    primary key (month_end_key, pathway_id)
);
go
