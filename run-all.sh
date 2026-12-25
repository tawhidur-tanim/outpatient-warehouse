#!/usr/bin/env bash
# Runs the sql and tests folders in file name order. This rebuilds the warehouse tables.
set -euo pipefail
cd "$(dirname "$0")"
for script in sql/*.sql tests/*.sql; do
    echo "== $script"
    docker compose exec -T sqlserver bash -c \
        "/opt/mssql-tools18/bin/sqlcmd -C -I -b -W -S localhost -U sa -P \"\$MSSQL_SA_PASSWORD\" -i /$script"
done
