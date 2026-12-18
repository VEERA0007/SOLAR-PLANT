@echo off
setlocal EnableExtensions
title Solar Plant - internet address for the laptop server
cd /d "%~dp0"

rem Gives the laptop server a secure https:// address that works outside the office Wi-Fi,
rem using Tailscale Funnel (free). Run Setup-Solar-Server.bat first.
rem (SETUP_DRYRUN=1 is only used by the automatic test.)
set "DRY="
if defined SETUP_DRYRUN set "DRY=1"
set "PORT=3000"

echo.
echo ================================================
echo    Internet address for the laptop server
echo ================================================
echo This uses Tailscale Funnel, which is free. When the browser opens,
echo sign in with your Google or Microsoft account to create the Tailscale account.
echo.

if defined DRY (
  echo [dry run] install and start Tailscale Funnel for port %PORT%
  exit /b 0
)

set "TS="
where tailscale >nul 2>nul
if not errorlevel 1 set "TS=tailscale"
if not defined TS if exist "%ProgramFiles%\Tailscale\tailscale.exe" set "TS=%ProgramFiles%\Tailscale\tailscale.exe"

if not defined TS (
  where winget >nul 2>nul
  if errorlevel 1 (
    echo This Windows cannot install Tailscale by itself.
    echo Opening the download page. Install it, then double-click this file again.
    start "" "https://tailscale.com/download/windows"
    pause
    exit /b 1
  )
  echo Installing Tailscale. Click Yes if Windows asks.
  winget install -e --id Tailscale.Tailscale --accept-package-agreements --accept-source-agreements
  echo.
  echo Tailscale is installed. Close this window and double-click Setup-Internet-Address.bat once more.
  pause
  exit /b 0
)

echo Signing in to Tailscale. A browser window opens, finish the sign-in there.
"%TS%" up
echo.
echo Turning on the internet address. If this says Funnel is not enabled, it shows a web link:
echo open that link, click Enable, and this window carries on by itself.
echo.
"%TS%" funnel --bg %PORT%
echo.
echo ------------------------------------------------
"%TS%" funnel status
echo ------------------------------------------------
echo.
echo The https:// address above is the internet address of your laptop server.
echo Write it down or copy it. It is the SERVER_URL for the app.
echo Keep the laptop on, awake and online while staff use the app.
echo.
pause
exit /b 0
