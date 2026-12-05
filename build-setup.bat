@echo off
title Bijzaak Studio's - Setup bouwen
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0build-setup.ps1"
if errorlevel 1 (
  echo.
  echo Er ging iets mis. Zie de melding hierboven.
)
pause
