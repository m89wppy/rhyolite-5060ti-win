@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0start-rhyolite.ps1" %*
pause
