@echo off
setlocal EnableExtensions EnableDelayedExpansion
title IDM Clean Activate v2.0

:: ============================================================================
::  IDM Clean Update + Activation v2.0
::  Simple registry activation - works reliably
:: ============================================================================

set "MODE=register"
set "SHOW_HELP=0"

if not "%~1"=="" (
  for %%A in (%*) do (
    if /i "%%A"=="/register" set "MODE=register"
    if /i "%%A"=="/freeze" set "MODE=freeze"
    if /i "%%A"=="/reset" set "MODE=reset"
    if /i "%%A"=="/status" set "MODE=status"
    if /i "%%A"=="/help" set "SHOW_HELP=1"
    if /i "%%A"=="/?" set "SHOW_HELP=1"
  )
)
if "%SHOW_HELP%"=="1" goto :usage

:: Administrator check
fltmc >nul 2>&1
if errorlevel 1 (
  echo   Requesting administrator rights...
  powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -Verb RunAs" >nul 2>&1
  exit /b
)

set "WORK=%LOCALAPPDATA%\IDM_Clean"
if not exist "%WORK%" mkdir "%WORK%" >nul 2>&1
set "LOG=%WORK%\idm_clean.log"

set "IDM_DIR=%ProgramFiles(x86)%\Internet Download Manager"
if not exist "%IDM_DIR%\IDMan.exe" set "IDM_DIR=%ProgramFiles%\Internet Download Manager"
set "IDM_EXE=%IDM_DIR%\IDMan.exe"

cls
echo ============================================================================
echo  IDM Clean Activate v2.0
echo ============================================================================
echo.

:: Check if IDM is installed
if not exist "%IDM_EXE%" (
  echo   ERROR: IDM not found at:
  echo   %IDM_EXE%
  pause
  exit /b 1
)

echo   IDM found: %IDM_EXE%
echo.

:: Close IDM if running
taskkill /f /im IDMan.exe >nul 2>&1
taskkill /f /im IDMBroker.exe >nul 2>&1

echo   Applying registry registration...

:: Set registration values (matching crack EXE)
reg add "HKCU\Software\DownloadManager" /v FName /t REG_SZ /d "%USERNAME%" /f >nul 2>&1
reg add "HKCU\Software\DownloadManager" /v LName /t REG_SZ /d "" /f 2>&1 | Out-Null
reg add "HKCU\Software\DownloadManager" /v Registered /t REG_DWORD /d 1 /f 2>&1 | Out-Null
reg add "HKCU\Software\DownloadManager" /v tvfrdt /t REG_DWORD /d 0 /f 2>&1 | Out-Null
reg add "HKCU\Software\DownloadManager" /v radxcnt /t REG_DWORD /d 0 /f 2>&1 | Out-Null
reg add "HKCU\Software\DownloadManager" /v LstCheck /t REG_DWORD /d 0 /f 2>&1 | Out-Null
reg add "HKCU\Software\DownloadManager" /v LastCheckQU /t REG_DWORD /d 0 /f 2>&1 | Out-Null
reg add "HKLM\SOFTWARE\Wow6432Node\Internet Download Manager" /v AdvIntDriverEnabled2 /t REG_DWORD /d 1 /f 2>&1 | Out-Null
reg add "HKLM\SOFTWARE\Wow6432Node\Internet Download Manager" /v Registered /t REG_DWORD /d 1 /f 2>&1 | Out-Null

echo   Registration applied.
echo.

echo   ============================================================================
echo   Done! Check IDM Help -> About
echo   ============================================================================
pause
exit /b 0

:run_status
echo [STATUS] IDM Activation Status
echo.
reg.exe query "HKCU\Software\DownloadManager" /v FName 2>&1 | findstr /i "FName"
reg.exe query "HKCU\Software\DownloadManager" /v Registered 2>&1 | findstr /i "Registered"
reg.exe query "HKLM\SOFTWARE\Wow6432Node\Internet Download Manager" /v AdvIntDriverEnabled2 2>&1 | findstr /i "AdvIntDriverEnabled2"
echo.
pause
exit /b 0

:usage
echo Usage: %~nx0 [options]
echo.
echo   (no options)   Apply lifetime registration
echo   /register        Lifetime registration
echo   /reset           Unlock trial state
echo   /status          Show current activation state
echo   /help            Show this help
echo.
exit /b 0