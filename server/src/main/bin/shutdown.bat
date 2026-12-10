@echo off
rem ===========================================================================
rem  Ciewer stop script (Windows)
rem
rem  1) try a graceful stop first (lets Spring run @PreDestroy so jodconverter
rem     can shut its LibreOffice down by itself)
rem  2) otherwise force kill the process tree, then verify and retry with
rem     PowerShell if taskkill was not effective
rem  3) always clean up leftover LibreOffice (soffice.bin / soffice.exe)
rem     processes via stop-office.ps1 - force killing the JVM skips @PreDestroy
rem     and those orphans also lock the deploy directory on disk.
rem
rem  Works from <release>/ or <release>/bin (stop-office.ps1 detects the root).
rem  ASCII only on purpose: works under any console code page.
rem ===========================================================================
setlocal EnableExtensions
set "BASE_DIR=%~dp0"
set "PORT=8012"
if defined CIEWER_SERVER_PORT set "PORT=%CIEWER_SERVER_PORT%"
if defined KK_SERVER_PORT set "PORT=%KK_SERVER_PORT%"
set "JPID="

rem ---- 1) locate the java process listening on the web port -----------------
for /f "tokens=5" %%p in ('netstat -ano ^| findstr ":%PORT%" ^| findstr "LISTENING"') do (
    set "JPID=%%p"
    goto :got_pid
)

:got_pid
if not defined JPID (
    echo Ciewer is not running on port %PORT%
    goto :stop_office
)

echo Stopping Ciewer (PID %JPID%) ...
rem Graceful: on Windows this only works for processes owning a top level
rem window, for a console JVM it usually does nothing - the port check decides.
taskkill /PID %JPID% >nul 2>&1
if errorlevel 1 goto :force_kill

rem give it up to 5 seconds to shut down on its own
set /a WAIT=0
:wait_loop
netstat -ano | findstr ":%PORT%" | findstr "LISTENING" >nul 2>&1
if errorlevel 1 goto :java_stopped
set /a WAIT+=1
if %WAIT% geq 5 goto :force_kill
ping -n 2 127.0.0.1 >nul 2>&1
goto :wait_loop

:force_kill
echo Force stopping Ciewer (PID %JPID%) ...
rem /T also takes down the LibreOffice children started by jodconverter
taskkill /PID %JPID% /T /F >nul 2>&1
ping -n 2 127.0.0.1 >nul 2>&1
netstat -ano | findstr ":%PORT%" | findstr "LISTENING" >nul 2>&1
if errorlevel 1 goto :java_stopped

echo taskkill did not take effect, retrying with PowerShell ...
powershell -NoProfile -ExecutionPolicy Bypass -Command "Stop-Process -Id %JPID% -Force -ErrorAction SilentlyContinue" >nul 2>&1
ping -n 3 127.0.0.1 >nul 2>&1
netstat -ano | findstr ":%PORT%" | findstr "LISTENING" >nul 2>&1
if errorlevel 1 goto :java_stopped
echo [WARN] Port %PORT% is still in use. Run this script as Administrator.

:java_stopped
echo Ciewer stopped.

rem ---- 2) clean up leftover LibreOffice processes ---------------------------
:stop_office
if exist "%BASE_DIR%stop-office.ps1" (
    powershell -NoProfile -ExecutionPolicy Bypass -File "%BASE_DIR%stop-office.ps1" -DeployRoot "%BASE_DIR%"
) else (
    echo [WARN] stop-office.ps1 not found, skip LibreOffice cleanup
)

endlocal