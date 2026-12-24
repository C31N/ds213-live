@echo off
setlocal
set "interactive=1"
set "dashboardMode="
if /I "%~1"=="--usb-check" (
  set "interactive=0"
  if not "%~2"=="" goto usage
  goto usbCheck
) else if /I "%~1"=="--offline-test" (
  set "interactive=0"
  if not "%~2"=="" goto usage
  goto offlineCheck
) else if /I "%~1"=="--signals" (
  if not "%~2"=="" goto usage
  goto signals
) else if /I "%~1"=="--self-test" (
  set "interactive=0"
  set "dashboardMode=-SelfTest"
) else if /I "%~1"=="--demo" (
  set "dashboardMode=-Demo"
) else if /I "%~1"=="--local" (
  set "dashboardMode=-LocalInterface"
) else if not "%~1"=="" (
  goto usage
)
if not "%~2"=="" goto usage
where pwsh.exe >nul 2>nul
if errorlevel 1 goto missingPwsh
if not exist "%~dp0DS213-Dashboard.ps1" goto missingDashboard
pwsh.exe -STA -NoProfile -File "%~dp0DS213-Dashboard.ps1" %dashboardMode%
set "rc=%errorlevel%"
if "%rc%"=="0" exit /b 0
echo.
echo DS213 wurde mit Fehlercode %rc% beendet.
goto failed

:missingPwsh
echo PowerShell 7 wurde nicht gefunden.
set "rc=1"
goto failed

:missingDashboard
echo DS213-Dashboard.ps1 fehlt im Programmordner.
set "rc=1"
goto failed

:usbCheck
where pwsh.exe >nul 2>nul
if errorlevel 1 goto missingPwsh
if not exist "%~dp0DS213-USB-Vorcheck.ps1" (
  echo DS213-USB-Vorcheck.ps1 fehlt im Programmordner.
  exit /b 1
)
pwsh.exe -NoProfile -File "%~dp0DS213-USB-Vorcheck.ps1"
exit /b %errorlevel%

:offlineCheck
where pwsh.exe >nul 2>nul
if errorlevel 1 goto missingPwsh
if not exist "%~dp0DS213-Offline-Test.ps1" (
  echo DS213-Offline-Test.ps1 fehlt im Programmordner.
  exit /b 1
)
pwsh.exe -NoProfile -File "%~dp0DS213-Offline-Test.ps1"
exit /b %errorlevel%

:signals
where pwsh.exe >nul 2>nul
if errorlevel 1 goto missingPwsh
if not exist "%~dp0DS213-Signalstudio.ps1" goto missingDashboard
pwsh.exe -STA -NoProfile -File "%~dp0DS213-Signalstudio.ps1"
set "rc=%errorlevel%"
if "%rc%"=="0" exit /b 0
goto failed

:usage
echo Verwendung: DS213-Live.cmd [--demo^|--local^|--self-test^|--usb-check^|--offline-test^|--signals]
exit /b 2

:failed
if "%interactive%"=="1" pause
exit /b %rc%
