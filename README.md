# Outpatient data warehouse

A SQL Server 2022 warehouse for patient, referral and outpatient appointment extracts. It reports referral-to-treatment (RTT) waits and lists patients who may have been lost on the waiting list. All T-SQL, run in Docker.

The hospital and patients are made up. The data is the v3 sample from [synthetic-hospital-data](https://github.com/ThomUK/synthetic-hospital-data) (MIT, see `THIRD_PARTY_NOTICES.txt`).

![Year-long waits at each month end](docs/year-long-waits.png)

## Result

A pathway is one patient's wait from referral to treatment. It gets flagged when the patient hasn't attended for 26 weeks and has nothing booked. At the end of September 2025, 505 pathways had waited a year or more and 474 of those were flagged.

| | Open | Flagged | Flagged and known to be lost |
|---|---|---|---|
| All waits | 4,035 | 855 | 429 |
| 52 weeks or more | 505 | 474 | 368 |

The data comes with a list of referrals that were lost on purpose. The flag caught all 429 that had waited 26 weeks or more. Not every flagged patient is lost, and 262 of the 855 were first seen after September.

September is used because the data, including bookings, stops in March 2026.

## Tables

| Table | One row per | Rows |
|---|---|---|
| `dw.fact_appointment` | appointment, including cancelled | 315,528 |
| `dw.fact_rtt_pathway` | RTT pathway | 36,331 |
| `dw.fact_rtt_month_end` | open pathway at each month end | 143,498 |
| `dw.dim_patient` | patient version (new GP practice or postcode) | 40,295 |

198 hospital numbers were merged into others, so count patients by `current_mrn`.

`etl.run_load` is one transaction. It stops if the appointment or referral extract is more than 10% smaller than the warehouse, or if more than 1% of either is rejected. Otherwise bad rows go to `etl.rejected_row` with a reason. `sql/08_nightly_job.sql` schedules it for 02:00, with the date fixed at 31 March 2026 for the sample.

The tests check 648 RTT rows and 1,044 outpatient rows against the monthly counts published with the data. There are also tests for repeat loads, late clock stops and loads that should fail.

## Run it

Needs Docker, `curl` and `unzip`.

1. Copy `.env.example` to `.env` and set a strong password.
2. `bash get-data.sh`
3. `docker compose up -d` and wait about 30 seconds.
4. `bash run-all.sh` (rebuilds the warehouse every time)

The `report` views can be opened from Excel or Power BI at `localhost,1437`.

A three-page [Power BI report](power-bi/README.md) is in `power-bi`.

## Limits

- The sample's first clock starts are in July 2022, so part of the rise in the chart is the sample filling up.
- The patient file is a single snapshot. Only the tests show patient history working.
- Every load compares every row.
