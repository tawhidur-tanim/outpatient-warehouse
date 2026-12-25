# Signs in with your Windows login.
# The 02:00 SQL Agent job is only created if you add -NightlyJob.
param([string]$Server = 'localhost', [switch]$NightlyJob)
$ErrorActionPreference = 'Stop'
$env:DataFolder = Join-Path $PSScriptRoot 'data'   # the SQL files read this as $(DataFolder)

foreach ($folder in 'sql', 'tests') {
    foreach ($script in Get-ChildItem (Join-Path $PSScriptRoot $folder) -Filter *.sql | Sort-Object Name) {
        if ($script.Name -eq '08_nightly_job.sql' -and -not $NightlyJob) { continue }
        Write-Host "== $folder/$($script.Name)"
        sqlcmd -S $Server -E -C -I -b -W -i $script.FullName
        if ($LASTEXITCODE -ne 0) { throw "$($script.Name) failed." }
    }
}
