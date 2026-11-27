@echo off
rem Double-click to update, build and play VIctory-iSKi-Nvidia (see scripts\play.ps1).
rem First time: drag your game folder onto this file, or run: Play.cmd "D:\path\to\game"
if "%~1"=="" (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\play.ps1"
) else (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\play.ps1" -Game "%~1"
)
pause
