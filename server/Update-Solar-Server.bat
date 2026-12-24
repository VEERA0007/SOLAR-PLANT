@echo off
setlocal EnableExtensions
title Solar Plant server - update
cd /d "%~dp0"

rem Double-click this file to bring THIS server folder up to date with the newest version on GitHub.
rem It replaces only the program files (src, public, scripts and a few files next to them).
rem Your data folder, your backups and your settings file (.env) are never touched.

echo.
echo ================================================
echo    Solar Plant server - update to the newest version
echo ================================================
echo.

if not exist "server.mjs" (
  echo This file must be inside the server folder, the one that has server.mjs in it.
  echo Move it there and double-click it again.
  echo.
  if not defined UPDATE_NOPAUSE pause
  exit /b 1
)

rem The GitHub address that holds the project (owner/name). Change this one line if the project lives somewhere else.
rem The repository must be public so the laptop can download it without signing in.
set "SOLAR_REPO=VEERA0007/SOLAR-PLANT"

set "WORK=%TEMP%\solar-plant-update"
if exist "%WORK%" rmdir /s /q "%WORK%"
mkdir "%WORK%"

echo Downloading the newest version from GitHub. This takes a minute or two...
powershell -NoProfile -ExecutionPolicy Bypass -Command "try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; $ProgressPreference = 'SilentlyContinue'; Invoke-WebRequest -UseBasicParsing -Uri 'https://github.com/%SOLAR_REPO%/archive/refs/heads/main.zip' -OutFile '%WORK%\main.zip'; Expand-Archive -LiteralPath '%WORK%\main.zip' -DestinationPath '%WORK%\new' -Force } catch { Write-Host $_.Exception.Message; exit 1 }"
if errorlevel 1 (
  echo.
  echo Could not download the new version. Please check the internet and try again.
  echo.
  if not defined UPDATE_NOPAUSE pause
  exit /b 1
)

set "NEW="
for /d %%D in ("%WORK%\new\*") do if exist "%%D\server\server.mjs" set "NEW=%%D\server"
if not defined NEW (
  echo.
  echo The download did not look right, so nothing was changed. Please try again later.
  echo.
  if not defined UPDATE_NOPAUSE pause
  exit /b 1
)

echo Updating the program files...
robocopy "%NEW%\src" "%CD%\src" /MIR /NFL /NDL /NJH /NJS /NP >nul
if errorlevel 8 goto copyfail
robocopy "%NEW%\public" "%CD%\public" /MIR /NFL /NDL /NJH /NJS /NP >nul
if errorlevel 8 goto copyfail
robocopy "%NEW%\scripts" "%CD%\scripts" /MIR /NFL /NDL /NJH /NJS /NP >nul
if errorlevel 8 goto copyfail
robocopy "%NEW%" "%CD%" *.bat server.mjs package.json README.md .env.example /XF Update-Solar-Server.bat /NFL /NDL /NJH /NJS /NP >nul
if errorlevel 8 goto copyfail
echo [OK] The program files are up to date. Your data and settings were not touched.

if defined UPDATE_NORESTART goto afterrestart
echo Restarting the server...
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-CimInstance Win32_Process | Where-Object { $_.Name -eq 'node.exe' -and $_.CommandLine -like '*server.mjs*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }"

rem The black server window starts it again by itself after 5 seconds. If nothing did, start it here.
timeout /t 12 /nobreak >nul
powershell -NoProfile -ExecutionPolicy Bypass -Command "if (Get-CimInstance Win32_Process | Where-Object { $_.Name -eq 'node.exe' -and $_.CommandLine -like '*server.mjs*' }) { exit 0 } else { exit 1 }"
if errorlevel 1 start "Solar Plant server" "%CD%\scripts\start-solar-server.bat"
:afterrestart

rmdir /s /q "%WORK%" >nul 2>nul

echo.
echo ================================================
echo    Done. The server is running the newest version.
echo ================================================
echo  Look at the black server window: it now has a line that starts with "Veera AI".
echo  The phones need no change on this laptop. Install the newest app on the phones.
echo.
echo  Only the first time: double-click Setup-Auto-Repair.bat once. After that the laptop looks
echo  after the server and its internet address by itself.
echo.
if not defined UPDATE_NOPAUSE pause
exit /b 0

:copyfail
echo.
echo Some files could not be replaced. Close the black server window, then double-click this file again.
echo.
if not defined UPDATE_NOPAUSE pause
exit /b 1
