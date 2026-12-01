<#
  export_results.ps1 - writes the follow-up results to CSV files and the
  captured plans to .sqlplan files (open them in SSMS).
  Called by run_all.ps1; can also be run on its own:
      .\export_results.ps1 -Server "." -OutDir ".\results_followup"
#>
param(
    [string] $Server = ".",
    [string] $OutDir = ".\results_followup"
)

$ErrorActionPreference = "Stop"
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$planDir = Join-Path $OutDir "plans"
New-Item -ItemType Directory -Force -Path $planDir | Out-Null

function Export-Csv-Query([string] $name, [string] $query) {
    $file = Join-Path $OutDir "$name.csv"
    sqlcmd -S $Server -C -E -I -b -W -s "," -d BenchResults -Q "SET NOCOUNT ON; $query" -o $file
    if ($LASTEXITCODE -ne 0) { throw "Export of $name failed" }
    # drop the dashed line that sqlcmd writes under the header
    (Get-Content $file) | Where-Object { $_ -notmatch '^[-,]+$' } | Set-Content $file -Encoding utf8
    Write-Host "  $name.csv"
}

Export-Csv-Query "x_results"        "SELECT * FROM dbo.x_results ORDER BY id"
Export-Csv-Query "x_order"          "SELECT * FROM dbo.x_order ORDER BY run_id, round_no, position"
Export-Csv-Query "mixed_replicates" "SELECT * FROM dbo.results WHERE test IN ('mixed5', 'mixed5_dml') ORDER BY id"
Export-Csv-Query "mixed_keys"       "SELECT * FROM dbo.mixed_keys ORDER BY n"
Export-Csv-Query "x_bufferlog"      "IF OBJECT_ID('dbo.x_bufferlog') IS NOT NULL SELECT * FROM dbo.x_bufferlog ORDER BY id"
Export-Csv-Query "x_plan_operators" "SELECT * FROM dbo.x_plan_operators ORDER BY plan_id, node_id"

# one .sqlplan file per captured plan
$rows = sqlcmd -S $Server -C -E -I -b -h -1 -W -d BenchResults -Q "SET NOCOUNT ON; SELECT CONCAT(id, '|', test, '_', strategy, '_', COALESCE(variant, query_name, '')) FROM dbo.x_plans ORDER BY id"
foreach ($row in $rows) {
    if (-not $row.Trim()) { continue }
    $id, $name = $row.Trim().Split('|')
    $target = Join-Path $planDir "$($id)_$name.sqlplan"
    bcp "SELECT plan_xml FROM BenchResults.dbo.x_plans WHERE id = $id" queryout $target -S $Server -T -u -c -C 65001 | Out-Null
    Write-Host "  plans\$($id)_$name.sqlplan"
}
