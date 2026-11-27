@echo off
rem Opens the VIctory-iSKi-Nvidia launcher window (scripts\launcher.ps1).
rem Without a window: powershell -ExecutionPolicy Bypass -File scripts\play.ps1 -Game "D:\path\to\game"
start "" powershell -NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "%~dp0scripts\launcher.ps1"
