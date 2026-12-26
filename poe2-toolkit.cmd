@echo off
rem PoE2 Toolkit - all-in-one (auto pot / economy / ritual overlay / expedition overlay)
cd /d "%~dp0"
start "" powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0poe2-toolkit.ps1" %*
