@echo off
setlocal
where pwsh.exe >nul 2>nul
if errorlevel 1 (
  echo PowerShell 7.6 oder neuer in x64 wurde nicht gefunden. Siehe START-HIER.html.
  pause
  exit /b 1
)
pwsh.exe -NoLogo -NoProfile -Command "if ($PSVersionTable.PSVersion -lt [version]'7.6' -or [Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture -ne 'X64') { exit 2 }"
if errorlevel 1 (
  echo Bitte PowerShell ab 7.6 in x64 verwenden. Siehe START-HIER.html.
  pause
  exit /b 2
)
if /I "%~1"=="--check" (
  echo DS213 Live Studio: Laufzeit bereit.
  exit /b 0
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
  echo Verwendung: DS213-Live.cmd [--demo^|--local^|--check^|--self-test]
  exit /b 2
)
pwsh.exe -STA -NoProfile -File "%~dp0DS213-Dashboard.ps1"
if errorlevel 1 pause
