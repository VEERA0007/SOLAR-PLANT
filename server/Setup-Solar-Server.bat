@echo off
setlocal EnableExtensions
title Solar Plant laptop server - setup
cd /d "%~dp0"

rem Double-click this file once. It installs what is missing, makes the settings file, lets phones
rem reach the server, keeps the laptop awake, starts the server with Windows and opens the admin page.
rem (SETUP_DRYRUN=1 is only used by the automatic test: system changes are printed, not done.)
set "DRY="
if defined SETUP_DRYRUN set "DRY=1"
set "PORT=8000"

echo.
echo ================================================
echo    Solar Plant laptop server - one-time setup
echo ================================================
echo.

rem ---- 1. Administrator permission (firewall and sleep settings need it) ----
if not defined DRY (
  net session >nul 2>&1
  if errorlevel 1 (
    echo Windows will now ask for permission. Please click Yes.
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
  )
)

rem ---- 2. Node.js ----
where node >nul 2>nul
if errorlevel 1 (
  where winget >nul 2>nul
  if errorlevel 1 (
    echo Node.js is not installed and this Windows cannot install it by itself.
    echo Opening the download page. Install the LTS version, then double-click this file again.
    if not defined DRY start "" "https://nodejs.org"
    if not defined DRY pause
    exit /b 1
  )
  echo Node.js is not installed. Installing it now, this takes a few minutes...
  call :run winget install -e --id OpenJS.NodeJS.LTS --accept-package-agreements --accept-source-agreements
  echo.
  echo Node.js is installed. Close this window and double-click Setup-Solar-Server.bat once more.
  if not defined DRY pause
  exit /b 0
)
echo [OK] Node.js is installed.

rem ---- 3. Settings file ----
if not exist ".env" copy ".env.example" ".env" >nul
set "DATA=%USERPROFILE%\SolarPlantData"
rem a dash means skipped; these answers must never be empty for the clean-up lines below
set "BACKUP=-"
set "FBID=-"
echo.
echo Where should the company data be kept?
if not defined DRY set /p "DATA=Folder - just press Enter for %DATA% : "
echo.
echo Second drive or folder for backups. Just press Enter to skip for now.
if not defined DRY set /p "BACKUP=Backup folder: "
echo.
echo Firebase Project ID. Just press Enter to skip, it can be added later.
if not defined DRY set /p "FBID=Project ID: "

rem the automatic test gives its answers here instead of typing them
if defined DRY set "DATA=%CD%\setup-test-data"
if defined DRY if defined TEST_DATA set "DATA=%TEST_DATA%"
if defined DRY if defined TEST_BACKUP set "BACKUP=%TEST_BACKUP%"
if defined DRY if defined TEST_FBID set "FBID=%TEST_FBID%"

rem take away quotes and a last backslash the person may have typed
if not defined DATA set "DATA=-"
if not defined BACKUP set "BACKUP=-"
if not defined FBID set "FBID=-"
set "DATA=%DATA:"=%"
set "BACKUP=%BACKUP:"=%"
set "FBID=%FBID:"=%"
if not defined DATA set "DATA=%USERPROFILE%\SolarPlantData"
if not defined BACKUP set "BACKUP=-"
if not defined FBID set "FBID=-"
if "%DATA:~-1%"=="\" set "DATA=%DATA:~0,-1%"
if "%BACKUP:~-1%"=="\" set "BACKUP=%BACKUP:~0,-1%"
if "%DATA:~-1%"==":" set "DATA=%DATA%\SolarPlantData"
if "%BACKUP:~-1%"==":" set "BACKUP=%BACKUP%\SolarPlantBackup"
if "%DATA%"=="-" set "DATA=%USERPROFILE%\SolarPlantData"

if not exist "%DATA%" mkdir "%DATA%"
call :setenv SOLAR_DATA_DIR "%DATA%"
if not "%BACKUP%"=="-" if not exist "%BACKUP%" mkdir "%BACKUP%"
if not "%BACKUP%"=="-" call :setenv SOLAR_BACKUP_DIR "%BACKUP%"
if not "%FBID%"=="-" call :setenv FIREBASE_PROJECT_ID "%FBID%"
call :setenv PORT "%PORT%"
echo [OK] Settings saved in .env

rem ---- 4. Let phones on the Wi-Fi reach the server ----
call :run netsh advfirewall firewall delete rule name="Solar Plant server"
call :run netsh advfirewall firewall add rule name="Solar Plant server" dir=in action=allow protocol=TCP localport=%PORT% profile=private,domain
echo [OK] Phones on your Wi-Fi are allowed to reach the server.

rem ---- 5. Keep the laptop awake while plugged in ----
call :run powercfg /change standby-timeout-ac 0
call :run powercfg /change hibernate-timeout-ac 0
echo [OK] The laptop will not go to sleep while plugged in.

rem ---- 6. Start with Windows ----
if defined DRY (
  echo [dry run] create the startup shortcut
) else (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\make-shortcut.ps1" -Target "%~dp0scripts\start-solar-server.bat"
)
echo [OK] The server will start by itself when Windows starts.

rem ---- 7. Start it now ----
if defined DRY (
  echo [dry run] start the server and open the admin page
) else (
  start "Solar Plant server" "%~dp0scripts\start-solar-server.bat"
  timeout /t 6 /nobreak >nul
  start "" "http://localhost:%PORT%/admin"
)

set "LAN="
for /f "delims=" %%i in ('powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\lan-address.ps1"') do set "LAN=%%i"

echo.
echo ================================================
echo    Done. Two things left:
echo ================================================
echo  1. In the admin page that just opened, choose your admin e-mail and password.
echo     Only the admin needs them (they open the Admin Portal in the app).
echo  2. In the app, tap the login logo 5 times and enter this address:
if defined LAN (
  echo        %LAN%:%PORT%
) else (
  echo        the Wi-Fi address shown in the black server window
)
echo     then your admin e-mail and password. The phone must be on the same Wi-Fi.
echo.
echo  Keep the black server window open, or minimise it.
echo  For staff outside the office Wi-Fi, double-click Setup-Internet-Address.bat next.
echo.
if not defined DRY pause
exit /b 0

:run
if defined DRY (
  echo [dry run] %*
) else (
  %*
)
exit /b 0

:setenv
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\set-env.ps1" -Key %1 -Value %2 -Path "%~dp0.env"
exit /b 0
