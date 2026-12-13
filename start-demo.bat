@echo off
setlocal EnableDelayedExpansion
REM ===========================================================================
REM start-demo.bat - start the LOCAL Windows/OpenCode demo of the monitoring stack.
REM
REM WHAT IT STARTS (all free open-source binaries, no Docker, no Desktop):
REM   1. Python mock exporter  -> 127.0.0.1:9100/metrics
REM   2. Prometheus            -> http://127.0.0.1:9090
REM   3. Alertmanager          -> http://127.0.0.1:19093  (9093 is reserved by Windows)
REM   4. Grafana OSS           -> http://127.0.0.1:3000   (login admin / admin)
REM
REM If the tools are missing on a fresh machine, run this FIRST:
REM   powershell -ExecutionPolicy Bypass -File .\run-opencode.ps1 -NoPrompt
REM Then run this bat file.
REM
REM NOTE: this is a local demo with fake metrics. The real 7-container stack
REM       runs on Ubuntu Server with: bash setup-linux.sh
REM ===========================================================================

set ROOT=%~dp0
set T=%LOCALAPPDATA%\Temp\opencode\promtools
set PROM=%T%\prom\prometheus-2.53.0.windows-amd64\prometheus.exe
set AM=%T%\am\alertmanager-0.27.0.windows-amd64\alertmanager.exe
set GFROOT=%T%\grafana-full\grafana-v10.4.0
set GFEXE=%GFROOT%\bin\grafana-server.exe

if not exist "%T%" mkdir "%T%"
if not exist "%T%\tsdb-run" mkdir "%T%\tsdb-run"
if not exist "%T%\am-live-data" mkdir "%T%\am-live-data"

echo.
echo [1/4] Mock exporter on :9100
netstat -ano | findstr ":9100 " >nul
if !errorlevel!==0 (
  echo       already listening - skipping
) else (
  start "MockExporter" /MIN /D "%T%" python "%T%\mock_exporter.py"
  echo       started
)

echo.
echo [2/4] Prometheus on :9090
if not exist "%PROM%" (
  echo       MISSING %PROM% - run run-opencode.ps1 first
) else (
  netstat -ano | findstr ":9090 " >nul
  if !errorlevel!==0 (
    echo       already listening - skipping
  ) else (
    start "Prometheus" /MIN /D "%T%" "%PROM%" --config.file="%T%\prometheus-run.yml" --storage.tsdb.path="%T%\tsdb-run" --web.listen-address=127.0.0.1:9090 --web.enable-lifecycle
    echo       started
  )
)

echo.
echo [3/4] Alertmanager on :19093
if not exist "%AM%" (
  echo       MISSING %AM% - run run-opencode.ps1 first
) else (
  netstat -ano | findstr ":19093 " >nul
  if !errorlevel!==0 (
    echo       already listening - skipping
  ) else (
    start "Alertmanager" /MIN /D "%T%" "%AM%" --config.file="%T%\alertmanager-live.yml" --storage.path="%T%\am-live-data" --web.listen-address=127.0.0.1:19093
    echo       started
  )
)

echo.
echo [4/4] Grafana OSS on :3000
if not exist "%GFEXE%" (
  echo       MISSING %GFEXE% - download Grafana OSS first
) else (
  netstat -ano | findstr ":3000 " >nul
  if !errorlevel!==0 (
    echo       already listening - skipping
  ) else (
    set GF_SECURITY_ADMIN_PASSWORD=admin
    set GF_SERVER_HTTP_PORT=3000
    set GF_SERVER_HTTP_ADDR=127.0.0.1
    set GF_SERVER_ROOT_URL=http://127.0.0.1:3000/
    set GF_PATHS_DATA=%T%\grafana-data2
    set GF_PATHS_PROVISIONING=%T%\grafana-demo\provisioning
    set GF_USERS_ALLOW_SIGN_UP=false
    set GF_AUTH_ANONYMOUS_ENABLED=false
    set GF_ANALYTICS_REPORTING_ENABLED=false
    REM Working directory MUST be the Grafana root (where public\ lives).
    start "Grafana" /MIN /D "%GFROOT%" "%GFEXE%"
    echo       started
  )
)

echo.
echo Waiting 15 seconds for the services to come up...
ping -n 16 127.0.0.1 >nul

echo.
echo ============ STATUS ============
curl -s http://127.0.0.1:9100/metrics | findstr "node_network_receive_bytes_total" >nul
if !errorlevel!==0 (echo mock exporter  : UP) else (echo mock exporter  : check manually)
curl -s http://127.0.0.1:9090/-/healthy | findstr /I "healthy" >nul
if !errorlevel!==0 (echo Prometheus     : UP) else (echo Prometheus     : check manually)
curl -s http://127.0.0.1:19093/-/ready | findstr /I "OK" >nul
if !errorlevel!==0 (echo Alertmanager   : UP) else (echo Alertmanager   : check manually)
curl -s http://127.0.0.1:3000/api/health | findstr /I "database" >nul
if !errorlevel!==0 (echo Grafana        : UP) else (echo Grafana        : check manually)

echo.
echo ============ OPEN THESE ============
echo   Prometheus  http://127.0.0.1:9090/alerts
echo   Alertmanager http://127.0.0.1:19093/#/alerts
echo   Grafana      http://127.0.0.1:3000/d/network-traffic   (admin / admin)
echo.
echo To stop everything:
echo   taskkill /IM prometheus.exe /F ^& taskkill /IM alertmanager.exe /F ^& taskkill /IM grafana-server.exe /F ^& taskkill /IM python.exe /F
echo.
endlocal
