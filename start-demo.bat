@echo off
setlocal EnableDelayedExpansion
REM ===========================================================================
REM start-demo.bat - start the LOCAL Windows/OpenCode demo of the monitoring stack.
REM
REM WHAT IT STARTS (all free open-source binaries, no Docker, no Desktop):
REM   1. Python mock exporter  -> 127.0.0.1:9100/metrics
REM   2. Prometheus            -> http://127.0.0.1:9090
REM   3. Alertmanager          -> http://127.0.0.1:19093  (9093 reserved by Windows)
REM   4. Grafana OSS           -> http://127.0.0.1:3000   (login admin / admin)
REM
REM Binaries live in %LOCALAPPDATA%\Temp\opencode\promtools (downloaded by
REM run-opencode.ps1). ALL configs and the mock script live in this repo under
REM demo/ so they survive a machine/server restart.
REM On a fresh machine run FIRST:
REM   powershell -ExecutionPolicy Bypass -File .\run-opencode.ps1 -NoPrompt
REM
REM NOTE: this is a local demo with fake metrics. The real 7-container stack
REM       runs on Ubuntu Server with: bash setup-linux.sh
REM ===========================================================================

set ROOT=%~dp0
set ROOTNOBS=%ROOT:~0,-1%
set T=%LOCALAPPDATA%\Temp\opencode\promtools
set PROM=%T%\prom\prometheus-2.53.0.windows-amd64\prometheus.exe
set AM=%T%\am\alertmanager-0.27.0.windows-amd64\alertmanager.exe
set GFROOT=%T%\grafana-full\grafana-v10.4.0
set GFEXE=%GFROOT%\bin\grafana-server.exe

REM --- Generate working copies of configs from the repo (paths with /) ------
REM Store DATA in the repo's data\ folder (git-ignored) so it survives a restart.
REM Only the downloaded binaries and generated working configs stay in Temp.
if not exist "%ROOT%data\prometheus" mkdir "%ROOT%data\prometheus"
if not exist "%ROOT%data\alertmanager" mkdir "%ROOT%data\alertmanager"
if not exist "%ROOT%data\grafana" mkdir "%ROOT%data\grafana"
if not exist "%T%\grafana-prov\provisioning\datasources" mkdir "%T%\grafana-prov\provisioning\datasources"
if not exist "%T%\grafana-prov\provisioning\dashboards" mkdir "%T%\grafana-prov\provisioning\dashboards"

set RULES_FILE=%ROOTNOBS%\config\prometheus\rules\alerts.yml
set DEVICES_FILE=%ROOTNOBS%\config\prometheus\targets\devices.yml
set DASHBOARDS=%ROOTNOBS%\config\grafana\provisioning\dashboards\json
set RULES_FWD=%RULES_FILE:\=/%
set DEVICES_FWD=%DEVICES_FILE:\=/%
set DASH_FWD=%DASHBOARDS:\=/%
powershell -NoProfile -Command "(Get-Content '%ROOT%demo\prometheus-local.yml' -Raw).Replace('REPLACE_RULES_FILE','%RULES_FWD%').Replace('REPLACE_DEVICES_FILE','%DEVICES_FWD%') | Set-Content '%T%\prometheus-local.yml'"
powershell -NoProfile -Command "(Get-Content '%ROOT%demo\grafana-dashboards.yml' -Raw).Replace('REPLACE_DASHBOARDS','%DASH_FWD%') | Set-Content '%T%\grafana-prov\provisioning\dashboards\dashboards.yml'"
copy /Y "%ROOT%demo\grafana-datasources.yml" "%T%\grafana-prov\provisioning\datasources\datasources.yml" >nul
powershell -NoProfile -Command "(Get-Content '%ROOT%config\alertmanager\alertmanager.yml' -Raw).Replace('/run/secrets/smtp_password','%ROOTNOBS%/demo/smtp_password.demo') | Set-Content '%T%\alertmanager-local.yml'"

echo.
echo [1/4] Mock exporter on :9100
netstat -ano | findstr ":9100 " >nul
if !errorlevel!==0 (
  echo       already listening - skipping
) else (
  start "MockExporter" /MIN /D "%ROOT%" python "%ROOT%demo\mock_exporter.py"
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
    start "Prometheus" /MIN /D "%T%" "%PROM%" --config.file="%T%\prometheus-local.yml" --storage.tsdb.path="%ROOT%data\prometheus" --web.listen-address=127.0.0.1:9090 --web.enable-lifecycle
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
    start "Alertmanager" /MIN /D "%T%" "%AM%" --config.file="%T%\alertmanager-local.yml" --storage.path="%ROOT%data\alertmanager" --web.listen-address=127.0.0.1:19093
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
    set GF_PATHS_DATA=%ROOT%data\grafana
    set GF_PATHS_PROVISIONING=%T%\grafana-prov\provisioning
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
echo   Prometheus   http://127.0.0.1:9090/alerts
echo   Alertmanager http://127.0.0.1:19093/#/alerts
echo   Grafana      http://127.0.0.1:3000/d/instances-overview   (admin / admin)
echo.
echo To stop everything:
echo   taskkill /IM prometheus.exe /F ^& taskkill /IM alertmanager.exe /F ^& taskkill /IM grafana-server.exe /F ^& taskkill /IM python.exe /F
echo.
endlocal
