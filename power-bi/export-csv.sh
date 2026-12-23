#!/usr/bin/env bash
# Saves the five pbi views as CSV files for the Power BI report. Run it after run-all.sh.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p power-bi/csv
export_view() {
    docker compose exec -T sqlserver bash -c \
        "/opt/mssql-tools18/bin/sqlcmd -C -I -b -W -h -1 -s , -S localhost -U sa -P \"\$MSSQL_SA_PASSWORD\" -d OutpatientWarehouse \
         -Q \"SET NOCOUNT ON; SELECT $3 FROM pbi.$1 ORDER BY $4\"" > "power-bi/csv/$1.tmp"
    { echo "$2"; tr -d '\r' < "power-bi/csv/$1.tmp"; } > "power-bi/csv/$1.csv"
    rm "power-bi/csv/$1.tmp"
    echo "$1: $(($(wc -l < "power-bi/csv/$1.csv") - 1)) rows"
}
export_view date "date,month_start,month,financial_year" "*" "date"
export_view specialty "specialty_code,specialty" "*" "specialty_code"
export_view site "site_code,site" "*" "site_code"
export_view waiting_list "month_end,specialty_code,site_code,pathway_id,clock_start,days_waited,last_attended,needs_checking" \
    "month_end, specialty_code, site_code, pathway_id, clock_start, days_waited, ISNULL(CONVERT(VARCHAR(10), last_attended), ''), needs_checking" \
    "month_end, pathway_id"
export_view appointments "month_start,specialty_code,site_code,outcome,visit_type,contact_type,appointments" "*" "1, 2, 3, 4, 5, 6"
