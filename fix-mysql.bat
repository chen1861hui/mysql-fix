@echo off
rem Double-click to back up mysql\data and repair the damaged system tables.
rem Extra args are passed through, e.g.:  fix-mysql.bat -NoStart
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0fix-mysql.ps1" %*
pause
