@echo off
rem Starts the Solar Plant server and restarts it if it ever stops by itself.
rem Double-click this file. Keep the window open (minimise it) while employees use the app.
title Solar Plant server
cd /d "%~dp0.."

where node >nul 2>nul
if errorlevel 1 (
  echo Node.js is not installed. Install the LTS version from https://nodejs.org and run this again.
  pause
  exit /b 1
)

if not exist ".env" (
  echo.
  echo First time: creating the settings file ".env" from ".env.example".
  copy ".env.example" ".env" >nul
  echo Opening it now. Fill in FIREBASE_PROJECT_ID, save, close it, then press any key.
  notepad ".env"
  pause
)

:loop
echo.
echo [%date% %time%] Starting the server...
node server.mjs
echo.
echo [%date% %time%] The server stopped. Restarting in 5 seconds. Close this window to stop it for good.
timeout /t 5 /nobreak >nul
goto loop
