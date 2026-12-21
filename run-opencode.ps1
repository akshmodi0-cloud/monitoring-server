# =============================================================================
# run-opencode.ps1 - run/verify this project FROM OPENCODE ON WINDOWS.
#
# WHY: the full stack needs Linux + Docker, but you can still validate every
#      config and run the alert unit test here using the official Windows
#      binaries of promtool and amtool (both Apache-2.0, free).
#
# RUN:  powershell -ExecutionPolicy Bypass -File .\run-opencode.ps1
#       Add -StartLocal to also launch a local Prometheus on 127.0.0.1:9090
# =============================================================================
param(
    [switch]$StartLocal,   # start a temporary local Prometheus web UI
    [switch]$NoPrompt      # never ask questions (used for automation)
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$tmp  = Join-Path $env:LOCALAPPDATA 'Temp\opencode\promtools'
New-Item -ItemType Directory -Force -Path $tmp | Out-Null

function Ensure-Tool {
    param([string]$Url, [string]$ZipName, [string]$DestDir, [string]$ExeName)
    if (-not (Test-Path $DestDir)) { New-Item -ItemType Directory -Force -Path $DestDir | Out-Null }
    $found = Get-ChildItem -Path $DestDir -Recurse -Filter $ExeName -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($found) { return $found.FullName }
    $zip = Join-Path $tmp $ZipName
    if (-not (Test-Path $zip)) {
        Write-Host "Downloading $ExeName ..."
        Invoke-WebRequest -Uri $Url -OutFile $zip
    }
    Expand-Archive -Path $zip -DestinationPath $DestDir -Force
    return (Get-ChildItem -Path $DestDir -Recurse -Filter $ExeName | Select-Object -First 1).FullName
}

$promExe = Ensure-Tool `
  'https://github.com/prometheus/prometheus/releases/download/v2.53.0/prometheus-2.53.0.windows-amd64.zip' `
  'prometheus.zip' (Join-Path $tmp 'prom') 'promtool.exe'

$amExe = Ensure-Tool `
  'https://github.com/prometheus/alertmanager/releases/download/v0.27.0/alertmanager-0.27.0.windows-amd64.zip' `
  'alertmanager.zip' (Join-Path $tmp 'am') 'amtool.exe'

$promServer = (Get-ChildItem -Path (Join-Path $tmp 'prom') -Recurse -Filter 'prometheus.exe' | Select-Object -First 1).FullName

# Prometheus rule_files uses a LINUX path; make a Windows copy for local checks.
$rulesWin = (Join-Path $root 'config\prometheus\rules\alerts.yml').Replace('\','/')
$promSrc  = Join-Path $root 'config\prometheus\prometheus.yml'
$demoSrc  = Join-Path $root 'docs\demo-alert-test.yml'

$cfgLocal = Join-Path $tmp 'prometheus-win-check.yml'
(Get-Content $promSrc -Raw).Replace('/etc/prometheus/rules/*.yml', $rulesWin) | Set-Content $cfgLocal

$demoLocal = Join-Path $tmp 'demo-win-check.yml'
(Get-Content $demoSrc -Raw).Replace('/config/prometheus/rules/alerts.yml', $rulesWin) | Set-Content $demoLocal

$failures = 0
function Run-Check {
    param([string]$Label, [string]$Exe, [string[]]$CliArgs)
    Write-Host "`n===== $Label =====" -ForegroundColor Cyan
    & $Exe @CliArgs
    if ($LASTEXITCODE -ne 0) {
        Write-Host "FAILED: $Label" -ForegroundColor Red
        $script:failures++
    } else {
        Write-Host "PASSED: $Label" -ForegroundColor Green
    }
}

Run-Check 'promtool check config' $promExe @('check', 'config', $cfgLocal)
Run-Check 'promtool check rules (infra)' $promExe @('check', 'rules', (Join-Path $root 'config\prometheus\rules\alerts.yml'))
Run-Check 'promtool check rules (ETL)'  $promExe @('check', 'rules', (Join-Path $root 'config\prometheus\rules\etl-alerts.yml'))
Run-Check 'amtool check-config'   $amExe  @('check-config', (Join-Path $root 'config\alertmanager\alertmanager.yml'))
Run-Check 'promtool test rules (synthetic alert demo)' $promExe @('test', 'rules', $demoLocal)

# Optional: start a real Prometheus process using a Windows-safe copy of the config.
$startIt = $StartLocal
if (-not $NoPrompt -and -not $StartLocal) {
    $answer = Read-Host 'Start a local Prometheus on http://127.0.0.1:9090? [y/N]'
    $startIt = ($answer -match '^[Yy]')
}
if ($startIt) {
    $liveCfg = Join-Path $tmp 'prometheus-win-live.yml'
    $txt = Get-Content $cfgLocal -Raw
    # On this Windows demo there are no Linux exporters, so keep only self-scrape.
    $txt = $txt -replace '(?s)  - job_name: node\r?\n.*?(?=  # ---- Promtail)', ''
    $txt = $txt -replace '(?s)  - job_name: promtail\r?\n.*?(?=# ={20,})', ''
    $txt = $txt -replace '"localhost:9090"', '"127.0.0.1:9090"'
    Set-Content $liveCfg $txt
    $dataDir = Join-Path $tmp 'tsdb'
    New-Item -ItemType Directory -Force -Path $dataDir | Out-Null
    $p = Start-Process -FilePath $promServer `
        -ArgumentList @("--config.file=$liveCfg", "--storage.tsdb.path=$dataDir", '--web.listen-address=127.0.0.1:9090') `
        -PassThru -WindowStyle Hidden `
        -RedirectStandardOutput (Join-Path $tmp 'prometheus.log') `
        -RedirectStandardError  (Join-Path $tmp 'prometheus.err')
    Start-Sleep -Seconds 5
    Write-Host "`nPrometheus started: PID $($p.Id) -> http://127.0.0.1:9090" -ForegroundColor Green
    Write-Host "Stop it with:  Stop-Process -Id $($p.Id)"
}

Write-Host "`nSUMMARY: failures = $failures" -ForegroundColor $(if ($failures -eq 0) { 'Green' } else { 'Red' })
if ($failures -gt 0) { exit 1 }
