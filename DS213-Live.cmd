@echo off
setlocal
where pwsh.exe >nul 2>nul
if errorlevel 1 (
  echo PowerShell 7 wurde nicht gefunden.
  pause
  exit /b 1
)
if /I "%~1"=="--self-test" (
  pwsh.exe -STA -NoProfile -File "%~dp0DS213-Dashboard.ps1" -SelfTest
  exit /b
)
if /I "%~1"=="--demo" (
  pwsh.exe -STA -NoProfile -File "%~dp0DS213-Dashboard.ps1" -Demo
  exit /b
)
if /I "%~1"=="--local" (
  pwsh.exe -STA -NoProfile -File "%~dp0DS213-Dashboard.ps1" -LocalInterface
  exit /b
)
if not "%~1"=="" (
  echo Verwendung: DS213-Live.cmd [--demo^|--local^|--self-test]
  exit /b 2
)
pwsh.exe -STA -NoProfile -File "%~dp0DS213-Dashboard.ps1"
if errorlevel 1 pause
