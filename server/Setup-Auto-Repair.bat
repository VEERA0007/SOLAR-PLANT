@echo off
setlocal EnableExtensions
title Solar Plant server - automatic repair
cd /d "%~dp0"

rem Double-click this file once. From then on the laptop checks the server every 5 minutes and looks
rem after it by itself: it starts the server if it stopped and switches the internet address on again.
rem It also stops the laptop from sleeping when the lid is closed while it is plugged in.
rem (SETUP_DRYRUN=1 is only used by the automatic test: system changes are printed, not done.)
set "DRY="
if defined SETUP_DRYRUN set "DRY=1"

echo.
echo ================================================
echo    Solar Plant server - automatic repair, one time
echo ================================================
echo.

if not defined DRY (
  net session >nul 2>&1
  if errorlevel 1 (
    echo Windows will now ask for permission. Please click Yes.
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
  )
)

call :run powercfg /setacvalueindex SCHEME_CURRENT SUB_BUTTONS LIDACTION 0
call :run powercfg /setactive SCHEME_CURRENT
call :run powercfg /change standby-timeout-ac 0
call :run powercfg /change hibernate-timeout-ac 0
echo [OK] While plugged in, the laptop keeps running when the lid is closed.

if defined DRY (
  echo [dry run] make the scheduled task
) else (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\make-repair-task.ps1" -Script "%~dp0scripts\check-server.ps1"
  if errorlevel 1 (
    echo.
    echo The automatic check could not be set up. Please send a photo of this window.
    echo.
    pause
    exit /b 1
  )
)
echo [OK] Every 5 minutes the laptop checks the server and its internet address.

echo.
echo Checking everything right now...
if defined DRY (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\check-server.ps1" -DryRun
) else (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\check-server.ps1"
)

echo.
echo ================================================
echo    Done. Nothing else to do.
echo ================================================
echo  What the check did is written in the file repair-log.txt in this folder.
echo  Keep the laptop plugged in and connected to a steady Wi-Fi or broadband, not a phone hotspot.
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
