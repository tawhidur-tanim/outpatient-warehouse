# Power BI report

Three pages: the waiting list, referrals to check, and appointments. The data is synthetic.

Open `OutpatientWaits.pbip` in Power BI Desktop and choose Refresh. It is empty until then. If the project is in a different folder on your computer, first set `DataFolder` under Transform data > Edit parameters to the full path of `power-bi\csv`.

The report reads CSV files, so it works without SQL Server. `export-csv.ps1` saves them from the `pbi` views in `sql/09_power_bi_views.sql`.

## Figures to check against

From the SQL, for all specialties and sites:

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

Month ends can't be added together, because a referral that waits a year is in 12 of them. The measures use the last month selected.
