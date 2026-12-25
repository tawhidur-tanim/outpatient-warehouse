# Outpatient data warehouse

Which patients have been forgotten on a waiting list? At the end of September 2025, 505 referrals had waited a year or more. In 474 of them the patient hadn't been seen for that referral in 26 weeks and had nothing booked for it. Most of the 505 turned out to be lost referrals.

This SQL Server project turns three hospital extracts (patients, referrals and outpatient appointments) into a small data warehouse. It reports referral-to-treatment (RTT) waiting times and outpatient activity, and lists the pathways someone should check. A pathway is one patient's wait, from referral to treatment.

The patients and the hospital are made up. The data comes from [synthetic-hospital-data](https://github.com/ThomUK/synthetic-hospital-data).

![Year-long waits at each month end](docs/year-long-waits.png)

## Main finding

A pathway is flagged when it has gone 26 weeks with no attendance and has no future appointment. At the end of September 2025:

| | Open pathways | Flagged | Flagged and known to be lost |
|---|---|---|---|
| All waits | 4,035 | 855 | 429 |
| 52 weeks or more | 505 | 474 | 368 |

The data set lists the referrals it planted as lost, so the flag can be tested. It found all 429 that had waited 26 weeks or more. A flag does not prove a referral is lost, because 262 of the 855 had their first appointment after September. Someone still needed to check that those had a booking coming.

September is used because the data stops in March 2026. After that, a missing booking may only mean the data ended.

## Design

| Table | One row per | Rows |
|---|---|---|
| `dw.fact_appointment` | Appointment slot, including cancelled ones | 315,528 |
| `dw.fact_rtt_pathway` | RTT pathway, updated as it moves on | 36,331 |
| `dw.fact_rtt_month_end` | Pathway still open at each month end | 143,498 |
| `dw.dim_patient` | Version of a patient | 40,295 |

There are also dimensions for date, specialty, site and attendance status.

- **Patient history:** a new GP practice or postcode starts a new version, so past activity stays with the old practice. Other changes overwrite the existing row.
- **Merged records:** 198 hospital numbers were replaced by another. `current_mrn` gives the number to count by.
- **Month-end snapshots:** each uses only the bookings known on that date. If a clock stop is entered late, the month ends after it are corrected.
- **Unknown codes:** these load against a row called Unknown, so they can be counted.

## Loading

`etl.run_load` runs as one transaction and logs the rows inserted, updated and deleted for each table. It takes about 20 seconds the first time.

- It stops if an extract is more than 10% smaller than the warehouse, because a cut-off file would look like thousands of deletions.
- It also stops if more than 1% of appointments or referrals are rejected.
- Appointments with a bad date and pathways with a bad clock start or stop go to `etl.rejected_row` with the reason. If the row was loaded before, it comes out of the warehouse until the date is fixed. Bad booking and cancellation dates are left blank.
- If anything fails, the warehouse stays as it was.

`sql/08_nightly_job.sql` sets up a SQL Server Agent job to run it at 02:00. The job uses a fixed date, 31 March 2026, because the sample stops there. Live data would use yesterday's date. The ETL is all T-SQL, with no SSIS.

## Tests

- All 648 RTT rows and all 1,044 outpatient rows match the monthly figures published with the data.
- A repeat load changes nothing.
- A changed GP practice, a late clock stop, a bad appointment date and a bad clock stop date are each handled as described above.
- The main finding is worked out again and must match the README.
- A cut-off extract, a duplicate appointment and an extract full of bad dates are all stopped, with no change to the warehouse.

## Run it

You need Docker, `curl` and `unzip`.

1. Copy `.env.example` to `.env` and set a strong password.
2. `bash get-data.sh`
3. `docker compose up -d`, then wait about 30 seconds.
4. `bash run-all.sh` (about a minute). Running it again rebuilds the warehouse from the start.

The views in `report` can be opened from Excel or Power BI at `localhost,1437`.

## Limits

- The extracts are full copies, so each load compares every row. A much bigger trust would need extracts of changes only.
- The sample patient file is a single snapshot, so only the tests show patient history working.
- Attendance status is the final one. The data also has a log of status changes, which is not used.

## Credits

Data: [ThomUK/synthetic-hospital-data](https://github.com/ThomUK/synthetic-hospital-data), v3 sample.
