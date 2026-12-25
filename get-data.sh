#!/usr/bin/env bash
# Gets the sample hospital data (70 MB zip) and extracts what the load and tests read.
set -euo pipefail
cd "$(dirname "$0")"
commit=10f840dbe7172b781bbf58a99dce34ab8d879d49
mkdir -p data
curl -fL -o data/sample-csv.zip "https://raw.githubusercontent.com/ThomUK/synthetic-hospital-data/$commit/data/v3/sample/sample-csv.zip"
unzip -o data/sample-csv.zip layer1/pas_patients.csv layer1/pas_adt_events.csv \
    layer1/pas_referrals.csv layer1/pas_outpatient_appointments.csv \
    reference/specialties.csv reference/sites.csv reference/attendance_status.csv \
    aggregate/rtt_incomplete.csv aggregate/op_monthly.csv answers/mess_log.csv -d data
chmod -R a+rX data
