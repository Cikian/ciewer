@echo off
rem ===========================================================================
rem  Ciewer portable startup script (Windows x64)
rem
rem  Usage:
rem    startup.bat        start in foreground, live log in this console
rem    startup.bat bg     start in background, log at ..\log\Ciewer.log
rem
rem  Design notes:
rem    * runs with the bundled jre\ , no Java required on the host
rem    * runs with the bundled libreoffice\ , no LibreOffice required on the host
rem    * every writable artefact (cache / temp / office profile / log) stays
rem      inside the package; if the package folder is read-only the script
rem      falls back to %%LOCALAPPDATA%%\Ciewer
rem    * nothing is registered, nothing is added to PATH, nothing is written
rem      outside the package except in the explicit fallback above
rem
rem  ASCII only on purpose: renders correctly under any console code page.
rem  Override with environment variables before running, for example:
rem      set KK_SERVER_PORT=8012
rem      set KK_OFFICE_PORTS=2001,2002
rem ===========================================================================
setlocal EnableExtensions

rem ---- 1) resolve package layout -------------------------------------------
set "BIN_DIR=%~dp0"
if "%BIN_DIR:~-1%"=="\" set "BIN_DIR=%BIN_DIR:~0,-1%"
for %%I in ("%BIN_DIR%\..") do set "APP_HOME=%%~fI"
set "CIEWER_BIN_FOLDER=%BIN_DIR%"

echo [Ciewer] package root : %APP_HOME%

set "JAR_FILE="
for %%F in ("%BIN_DIR%\Ciewer-*.jar") do (
    if exist "%%~fF" set "JAR_FILE=%%~fF"
)
if not defined JAR_FILE (
    echo [ERROR] Ciewer jar not found in %BIN_DIR%
    goto :fail
)

rem ---- 2) resolve java: bundled runtime first, host java as last resort ----
set "JAVA_EXE=%APP_HOME%\jre\bin\java.exe"
if exist "%JAVA_EXE%" goto :java_ready
if defined JAVA_HOME if exist "%JAVA_HOME%\bin\java.exe" set "JAVA_EXE=%JAVA_HOME%\bin\java.exe"
if exist "%JAVA_EXE%" goto :java_ready
set "JAVA_EXE=java"
echo [WARN] bundled JRE not found, falling back to java on PATH
:java_ready
echo [Ciewer] java        : %JAVA_EXE%

rem ---- 3) resolve LibreOffice: bundled first, autodetect as fallback -------
set "KK_OFFICE_HOME="
if exist "%APP_HOME%\libreoffice\program\soffice.exe" set "KK_OFFICE_HOME=%APP_HOME%\libreoffice"
if not defined KK_OFFICE_HOME if exist "%APP_HOME%\LibreOfficePortable\App\libreoffice\program\soffice.exe" set "KK_OFFICE_HOME=%APP_HOME%\LibreOfficePortable\App\libreoffice"
if defined KK_OFFICE_HOME (
    echo [Ciewer] office      : %KK_OFFICE_HOME%
) else (
    echo [WARN] bundled LibreOffice not found, will autodetect a system installation
)

rem ---- 3b) resolve CAD free-conversion deps: dwg2dxf + portable python -----
rem  cad.conversionmodule=3 needs: DWG --dwg2dxf--> DXF --python--> PDF.
rem  Both are bundled in tools\libredwg\ and python\; keep them OUT of file\
rem  because the nightly cache cleaner deletes the whole file\ directory.
set "KK_CAD_FREE_DWG2DXF="
if exist "%APP_HOME%\tools\libredwg\dwg2dxf.exe" set "KK_CAD_FREE_DWG2DXF=%APP_HOME%\tools\libredwg\dwg2dxf.exe"
set "KK_CAD_FREE_PYTHON="
if exist "%APP_HOME%\python\python.exe" set "KK_CAD_FREE_PYTHON=%APP_HOME%\python\python.exe"
if defined KK_CAD_FREE_DWG2DXF (
    echo [Ciewer] cad dwg2dxf : %KK_CAD_FREE_DWG2DXF%
) else (
    echo [WARN] bundled dwg2dxf not found, CAD preview needs a system dwg2dxf or conversionmodule=1
)
if defined KK_CAD_FREE_PYTHON (
    echo [Ciewer] cad python  : %KK_CAD_FREE_PYTHON%
) else (
    echo [WARN] bundled python not found, CAD preview needs a system python with ezdxf/pymupdf
)

rem ---- 4) pick a writable data root ---------------------------------------
set "DATA_ROOT=%APP_HOME%"
call :probe_write "%APP_HOME%"
if not errorlevel 1 goto :data_root_ready
set "DATA_ROOT=%LOCALAPPDATA%\Ciewer"
if not defined LOCALAPPDATA set "DATA_ROOT=%TEMP%\Ciewer"
echo [WARN] package folder is read-only, using %DATA_ROOT% for data instead
:data_root_ready

for %%D in ("%DATA_ROOT%\data\tmp" "%DATA_ROOT%\data\home" "%DATA_ROOT%\file" "%DATA_ROOT%\log") do (
    if not exist "%%~D" md "%%~D" >nul 2>&1
)
call :probe_write "%DATA_ROOT%\file"
if errorlevel 1 (
    echo [ERROR] data folder is not writable: %DATA_ROOT%\file
    goto :fail
)

rem ---- 5) export portable paths -------------------------------------------
set "KK_FILE_DIR=%DATA_ROOT%\file"
set "TMPDIR=%DATA_ROOT%\data\tmp"
set "TEMP=%DATA_ROOT%\data\tmp"
set "TMP=%DATA_ROOT%\data\tmp"
if not defined KK_SERVER_PORT set "KK_SERVER_PORT=8012"

echo [Ciewer] data root   : %DATA_ROOT%
echo [Ciewer] url         : http://127.0.0.1:%KK_SERVER_PORT%/

rem ---- 6) refuse to start twice on the same port --------------------------
netstat -ano | findstr ":%KK_SERVER_PORT%" | findstr "LISTENING" >nul 2>&1
if not errorlevel 1 (
    echo [WARN] port %KK_SERVER_PORT% already listening, Ciewer seems to be running
    goto :already_running
)

set "JAVA_OPTS=-Dfile.encoding=UTF-8 -Djava.awt.headless=true"
if defined CIEWER_JAVA_OPTS set "JAVA_OPTS=%CIEWER_JAVA_OPTS% %JAVA_OPTS%"
set "COMMON_OPTS=%JAVA_OPTS% -Djava.io.tmpdir="%DATA_ROOT%\data\tmp" -Dlogging.file.name="%DATA_ROOT%\log\Ciewer.log" -Dspring.config.location="%APP_HOME%\config\application.properties""

echo [Ciewer] starting ...
if /i "%~1"=="bg" goto :run_bg

rem ---- 7a) foreground: logs stream into this console ----------------------
"%JAVA_EXE%" %COMMON_OPTS% -jar "%JAR_FILE%"
echo [Ciewer] process exited with code %ERRORLEVEL%
goto :done

rem ---- 7b) background: detached, log file only ----------------------------
:run_bg
start "Ciewer" /b "%JAVA_EXE%" %COMMON_OPTS% -jar "%JAR_FILE%"
echo [Ciewer] started in background, log: %DATA_ROOT%\log\Ciewer.log
echo [Ciewer] stop with shutdown.bat
goto :done

:already_running
start "" "http://127.0.0.1:%KK_SERVER_PORT%/"
goto :done

:fail
endlocal
exit /b 1

:done
endlocal
exit /b 0

rem ---- helpers ------------------------------------------------------------
:probe_write
rem %1 = directory that must exist and be writable
if not exist "%~1" exit /b 1
> "%~1\.ciewer-write-test" echo ok 2>nul
if not exist "%~1\.ciewer-write-test" exit /b 1
del /q "%~1\.ciewer-write-test" >nul 2>&1
exit /b 0
