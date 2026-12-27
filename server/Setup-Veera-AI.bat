@echo off
setlocal EnableExtensions
title Solar Plant server - turn on Veera smart answers
cd /d "%~dp0"

rem Double-click this file ONCE to turn on Veera's smart answers (the real AI).
rem It saves your Anthropic key in the .env file on this laptop only, and restarts the server.

echo.
echo ================================================
echo    Turn on Veera smart answers
echo ================================================
echo.

if not exist "server.mjs" (
  echo This file must be inside the server folder, the one that has server.mjs in it.
  echo Move it there and double-click it again.
  echo.
  pause
  exit /b 1
)

echo You need an AI key from Anthropic. If you do not have one yet:
echo   1. Open  https://console.anthropic.com  and sign in.
echo   2. Add a little money under Billing (it is pay per use).
echo   3. Open Settings, then API Keys, then Create Key. Copy the key (it starts with sk-ant-).
echo.
echo When you have copied the key, come back here.
echo.
pause

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\set-veera-key.ps1" -Path "%~dp0.env"
if errorlevel 1 (
  echo.
  echo Nothing was saved. Double-click this file and try again.
  echo.
  pause
  exit /b 1
)

echo.
echo Done. In the app, open Veera. Under its name it should say "smart answers on".
echo.
pause
exit /b 0
