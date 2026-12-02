@echo off
rem Double-click to install the Zigbee platform interop tests on this PC.
rem Runs install_windows.ps1 next to this file (Windows blocks downloaded
rem PowerShell scripts unless asked like this), which installs what's
rem missing and opens the installer window.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install_windows.ps1"
if errorlevel 1 pause
