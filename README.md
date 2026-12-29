# Outpatient data warehouse

A data warehouse for hospital referrals and appointments, built to load every night. It finds patients who may have been lost on the waiting list.

SQL Server and Power BI. The hospital and patients are made up.

![Waiting list page of the Power BI report](docs/power-bi-waiting-list.png)

## What it found

A wait is flagged if the patient hasn't been seen for 26 weeks and has nothing booked. At the end of September 2025:

| | Open | Flagged | Flagged and really lost |
|---|---|---|---|
| All waits | 4,035 | 855 | 429 |
| 52 weeks or more | 505 | 474 | 368 |

The data comes with a list of referrals lost on purpose. The flag caught all 429 that had waited 26 weeks or more, but it also flags patients who aren't lost.

## How it works

```mermaid
flowchart LR
    csv[Daily extracts] --> load{Load checks}
    load -- too small or<br>too many bad rows --> stop[Nothing changes]
    load -- a few bad rows --> reject[Set aside<br>with a reason]
    load -- good rows --> dw[(Warehouse)]
    dw -- saved as CSV --> bi[Power BI]
```

The load is one transaction, so a failed night leaves yesterday's data as it was. The [notes](docs/notes.md) cover the load checks and tests.

## Run it

You need `sqlcmd` and SQL Server 2019 or later, able to read the project folder. The download is about 70 MB.

```powershell
powershell -ExecutionPolicy Bypass -File get-data.ps1
powershell -ExecutionPolicy Bypass -File run-all.ps1
```

This rebuilds the tables in a database called `OutpatientWarehouse` on `localhost`, using your Windows login. The [Power BI report](power-bi/README.md) works without SQL Server.

## Data

The v3 sample from [synthetic-hospital-data](https://github.com/ThomUK/synthetic-hospital-data) by Tom Smith, MIT licence (see [THIRD_PARTY_NOTICES.txt](THIRD_PARTY_NOTICES.txt)).
