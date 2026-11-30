@echo off
rem Plann: double-click to install and run
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0launcher\run-windows.ps1"
if errorlevel 1 pause
