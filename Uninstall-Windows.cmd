@echo off
rem Double-click to remove the Zigbee platform interop tests from this PC.
rem Runs uninstall_windows.ps1 next to this file (Windows blocks downloaded
rem PowerShell scripts unless asked like this). It lists what it will
rem remove and asks before removing anything.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0uninstall_windows.ps1"
pause
