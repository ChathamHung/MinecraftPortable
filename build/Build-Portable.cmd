@echo off
setlocal
cd /d "%~dp0"
title Minecraft Portable Builder
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Build-Portable.ps1" %*
set "RC=%ERRORLEVEL%"
echo.
if not "%RC%"=="0" (
  echo [BUILD FAILED] exit code %RC%
  echo Check the messages above for details.
)
rem Keep the window open when the script was started by double-click.
if "%~1"=="" pause
exit /b %RC%
