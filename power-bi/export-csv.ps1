# Saves the pbi views as CSV for the Power BI report. Run it after run-all.ps1.
param([string]$Server = 'localhost', [string]$Folder = (Join-Path $PSScriptRoot 'csv'))
$ErrorActionPreference = 'Stop'
New-Item $Folder -ItemType Directory -Force | Out-Null

function Export-View($view, $header, $order, $columns = '*') {
    $rows = @(sqlcmd -S $Server -E -C -I -b -W -h -1 -s ',' -d OutpatientWarehouse -Q "set nocount on; select $columns from pbi.$view order by $order")
    if ($LASTEXITCODE -ne 0) { throw "$view failed." }
    [IO.File]::WriteAllText((Join-Path $Folder "$view.csv"), ((@($header) + $rows) -join "`n") + "`n")
    Write-Host "${view}: $($rows.Count) rows"
}

Export-View date 'date,month_start,month,financial_year' 'date'
Export-View specialty 'specialty_code,specialty' 'specialty_code'
Export-View site 'site_code,site' 'site_code'
Export-View waiting_list 'month_end,specialty_code,site_code,pathway_id,clock_start,days_waited,last_attended,needs_checking' 'month_end, pathway_id' `
    "month_end, specialty_code, site_code, pathway_id, clock_start, days_waited, isnull(convert(varchar(10), last_attended), ''), needs_checking"
Export-View appointments 'month_start,specialty_code,site_code,outcome,visit_type,contact_type,appointments' '1, 2, 3, 4, 5, 6'
