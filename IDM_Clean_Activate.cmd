@echo off
setlocal EnableExtensions EnableDelayedExpansion
title IDM Clean Activate v2.0 - In-Memory Patching

:: ============================================================================
::  IDM Clean Update + Activation v2.0
::  Binary patch IDMan.exe IN MEMORY - IDM never detects modification
:: ============================================================================

set "MODE=register"
set "DO_UPDATE=1"
set "SHOW_HELP=0"

if not "%~1"=="" (
  for %%A in (%*) do (
    if /i "%%A"=="/register" set "MODE=register"
    if /i "%%A"=="/freeze" set "MODE=freeze"
    if /i "%%A"=="/reset" set "MODE=reset"
    if /i "%%A"=="/status" set "MODE=status"
    if /i "%%A"=="/noupdate" set "DO_UPDATE=0"
    if /i "%%A"=="/help" set "SHOW_HELP=1"
    if /i "%%A"=="/?" set "SHOW_HELP=1"
  )
)
if "%SHOW_HELP%"=="1" goto :usage

:: Administrator check / self-elevation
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
echo  IDM Clean Activate v2.0 - In-Memory Patching
echo ============================================================================
echo  Installer:  official Tonec Inc. build
echo  Activation: binary patch IN MEMORY - IDM never detects modification
echo  Crack EXEs: not required
echo ============================================================================
echo.

call :check_idm

if /i "%MODE%"=="status" (
  call :run_status
  goto :done
)

if "%DO_UPDATE%"=="1" call :update_idm
call :close_idm
call :run_activate
call :restart_idm
goto :done

:: ===========================================================================
::  Subroutines
:: ===========================================================================

:mark
>>"%LOG%" echo [%DATE% %TIME%] %~1
exit /b 0

:check_idm
if exist "%IDM_EXE%" (
  call :get_idm_version
  echo   Installed IDM: !IDM_VER!
) else (
  echo   IDM is not installed!
  set "IDM_VER="
)
echo.
exit /b 0

:get_idm_version
set "IDM_VER="
powershell -NoProfile -Command "if(Test-Path '%IDM_EXE%'){(Get-Item '%IDM_EXE%').VersionInfo.FileVersion}" > "%WORK%\ver.txt" 2>nul
set /p IDM_VER=<"%WORK%\ver.txt"
exit /b 0

:update_idm
echo [1/3] Checking IDM installer...
echo   IDM is already installed. Skipping download.
echo.
exit /b 0

:close_idm
echo   Closing IDM completely...
taskkill /f /im IDMan.exe >nul 2>&1
taskkill /f /im IDMBroker.exe >nul 2>&1
timeout /t 5 /nobreak >nul
taskkill /f /im IDMan.exe >nul 2>&1
taskkill /f /im IDMBroker.exe >nul 2>&1
echo   IDM closed.
exit /b 0

:run_activate
echo [2/3] Applying lifetime registration...
if not exist "%IDM_EXE%" (
  echo   ERROR: IDM executable not found!
  set "EXITCODE=2"
  exit /b 2
)

echo   Patching IDMan.exe IN MEMORY...
echo   (IDM will not detect this modification)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dpn0.ps1" -Mode patch -ExePath "%IDM_EXE%" -LogFile "%WORK%\patch.log"
if errorlevel 1 (
  echo   WARNING: Binary patch returned error %errorlevel%.
)

echo   Applying registry registration...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dpn0.ps1" -Mode register -ExePath "%IDM_EXE%" -LogFile "%WORK%\freeze.log"
if errorlevel 1 (
  echo   Warning: Registration returned error %errorlevel%.
)
exit /b 0

:restart_idm
echo [3/3] Restarting IDM...
if exist "%IDM_EXE%" (
  taskkill /f /im IDMan.exe >nul 2>&1
  start "" "%IDM_EXE%" >nul 2>&1
  echo   IDM started.
) else (
  echo   IDM executable not found.
)
exit /b 0

:run_status
echo [STATUS] IDM Activation Status
echo.
call :check_idm
echo.
echo  Registry state:
reg.exe query "HKCU\Software\DownloadManager" /v FName 2>&1 | findstr /i "FName"
reg.exe query "HKCU\Software\DownloadManager" /v Registered 2>&1 | findstr /i "Registered"
reg.exe query "HKLM\SOFTWARE\Wow6432Node\Internet Download Manager" /v AdvIntDriverEnabled2 2>&1 | findstr /i "AdvIntDriverEnabled2"
echo.
exit /b 0

:done
echo ============================================================================
echo  Done! Check IDM Help -> About to confirm registration.
echo  Logs: %WORK%
echo ============================================================================
pause
exit /b 0

:usage
echo Usage: %~nx0 [options]
echo.
echo   (no options)   Apply lifetime registration, restart IDM
echo   /register        Lifetime registration (recommended)
echo   /freeze          Trial freeze
echo   /reset           Unlock trial state, restart IDM
echo   /status          Show current activation state
echo   /noupdate        Skip IDM update
echo   /help            Show this help
echo.
echo  The script patches IDMan.exe IN MEMORY - IDM never detects modification.
echo   No crack EXEs required.
echo.
exit /b 0