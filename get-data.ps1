# Downloads the sample data (70 MB) and unzips only the files this project uses.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$commit = '10f840dbe7172b781bbf58a99dce34ab8d879d49'
$files = 'layer1/pas_patients.csv', 'layer1/pas_adt_events.csv', 'layer1/pas_referrals.csv',
         'layer1/pas_outpatient_appointments.csv', 'reference/specialties.csv', 'reference/sites.csv',
         'reference/attendance_status.csv', 'aggregate/rtt_incomplete.csv', 'aggregate/op_monthly.csv',
         'answers/mess_log.csv'
$data = Join-Path $PSScriptRoot 'data'
$zipPath = Join-Path $data 'sample-csv.zip'

New-Item $data -ItemType Directory -Force | Out-Null
Invoke-WebRequest "https://raw.githubusercontent.com/ThomUK/synthetic-hospital-data/$commit/data/v3/sample/sample-csv.zip" -OutFile $zipPath -UseBasicParsing

Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [IO.Compression.ZipFile]::OpenRead($zipPath)
try {
    foreach ($file in $files) {
        $target = Join-Path $data $file
        New-Item (Split-Path $target) -ItemType Directory -Force | Out-Null
        [IO.Compression.ZipFileExtensions]::ExtractToFile($zip.GetEntry($file), $target, $true)
    }
}
finally { $zip.Dispose() }
Write-Host "Data is in $data"
