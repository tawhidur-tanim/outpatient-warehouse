# Outpatient waiting times report

A three-page Power BI report on the outpatient warehouse. It shows who has waited too long and which referrals may have been lost. The data is synthetic.

| Page | What it answers |
|---|---|
| Waiting list | How many are waiting, how long, and is it getting worse? |
| Referrals to check | Who hasn't been seen for 26 weeks and has nothing booked? |
| Appointments | How many are missed or cancelled, and in which specialties? |

## Open it

1. Install Power BI Desktop (September 2026 or later).
2. Open `OutpatientWaits.pbip`.
3. If this folder isn't in `D:\Dev_Practice\Claude\github-upload\outpatient-warehouse`, choose **Transform data > Edit parameters** and set `DataFolder` to the full path of the `csv` folder.
4. Choose **Refresh**. The report opens empty until you do this.

## Check the numbers

These come from the warehouse, not from Power BI. With all specialties and sites selected, the cards should match.

| Waiting list | Sep 2024 | Sep 2025 | Mar 2026 |
|---|---|---|---|
| Still waiting | 3,962 | 4,035 | 4,198 |
| Within 18 weeks | 62.1% | 59.9% | 59.4% |
| Median wait (weeks) | 13.0 | 13.7 | 13.7 |
| 52 weeks or more | 365 | 505 | 574 |
| To check | 728 | 855 | 1,092 |
| To check, 52 weeks or more | 330 | 474 | 560 |

| Appointments | 2023/24 | 2024/25 | 2025/26 |
|---|---|---|---|
| Attended | 60,726 | 73,599 | 75,188 |
| Did not attend | 7.8% | 7.6% | 7.7% |
| Cancelled by hospital | 17.4% | 17.1% | 17.2% |
| By telephone | 18.7% | 18.8% | 18.7% |

## Design

- **Star schema:** two fact tables (`Waiting List`, `Appointments`) share three dimensions (`Date`, `Specialty`, `Site`). Filters run one way, from dimension to fact.
- **Month ends are never added together.** `Waiting List` has one row per referral at each month end, so a referral that waits a year appears 12 times. `Open Pathways` counts only the last date in the selection. The other waiting-list measures are built on it.
- **Percentages are worked out from totals,** not by averaging monthly percentages.
- **Views, not tables:** the five `pbi` views in `sql/09_power_bi_views.sql` hold only what the report needs. `export-csv.sh` saves them as CSV, so the report opens without SQL Server.

## Limits

- The data starts with referrals from July 2022, so nobody can reach 52 weeks before July 2023. Part of the early rise in long waits comes from that.
- After September 2025 the "to check" flag may count too many. The data ends in March 2026, so later bookings are missing.
- The flag is a prompt to look at the referral, not proof that it was lost.
