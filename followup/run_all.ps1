<#
  run_all.ps1 - runs the follow-up measurements and exports the results.

  Usage, in PowerShell, from this folder:
      .\run_all.ps1                          # all steps, default instance on this machine
      .\run_all.ps1 -Server "localhost\SQL2025"
      .\run_all.ps1 -Steps 05                # only one step (e.g. repeat the mixed workload)
      .\run_all.ps1 -Steps export            # only export the results

  Steps: 00 setup, 01 restore all, 02 test e, 03 test a, 04 test b, 05 test c, 06 re-run of test a, export.
  Every step writes a log file to the output folder. The script stops at the first error.
#>
param(
    [string]   $Server = ".",
    [string]   $OutDir = ".\results_followup",
    [string[]] $Steps  = @("00", "01", "02", "03", "04", "05", "export")
)

$ErrorActionPreference = "Stop"
# accept -Steps 1,2 as well as "01","02"
$Steps = $Steps | ForEach-Object { if ($_ -match '^\d$') { "0$_" } else { "$_" } }
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$scripts = [ordered]@{
    "00" = "00_setup.sql"
    "01" = "01_restore_all.sql"
    "02" = "02_e_columnstore_reads.sql"
    "03" = "03_a_l6_controls.sql"
    "04" = "04_b_dml_plans.sql"
    "05" = "05_c_mixed_replicates.sql"
    "06" = "06_a_l6_rerun.sql"
}

foreach ($key in $scripts.Keys) {
    if ($Steps -notcontains $key) { continue }
    $file = Join-Path $here $scripts[$key]
    $log  = Join-Path $OutDir ($scripts[$key] -replace '\.sql$', '.log')
    Write-Host ("{0}  {1} ..." -f (Get-Date -Format "HH:mm:ss"), $scripts[$key])
    # -C trust the local server certificate (ODBC Driver 18), -E Windows login, -b stop on error, -I QUOTED_IDENTIFIER ON (as in SSMS), -W/-s readable result sets
    sqlcmd -S $Server -C -E -b -I -W -s "|" -i $file -o $log
    if ($LASTEXITCODE -ne 0) {
        Write-Host "Error in $($scripts[$key]). See $log" -ForegroundColor Red
        exit 1
    }
}

if ($Steps -contains "export") {
    & (Join-Path $here "export_results.ps1") -Server $Server -OutDir $OutDir
}
Write-Host ("{0}  done. Results are in {1}" -f (Get-Date -Format "HH:mm:ss"), (Resolve-Path $OutDir))
