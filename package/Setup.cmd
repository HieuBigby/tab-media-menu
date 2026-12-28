@echo off
chcp 65001 >nul
title Tab Media Menu
if not exist "%~dp0install.ps1" (
  echo Hay giai nen file zip ra mot thu muc truoc, roi chay lai Setup.cmd.
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1"
echo.
pause
