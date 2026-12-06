@echo off
setlocal EnableExtensions
title IDM Clean Activate

:: ===========================================================================
::  IDM Clean Activate - launcher
::  Self-contained IDM lifetime activation (no third-party crack executable).
::
::  Usage:
::    IDM_Clean_Activate.cmd              activate (default)
::    IDM_Clean_Activate.cmd preview      show what activate would do
::    IDM_Clean_Activate.cmd status       show current state
::    IDM_Clean_Activate.cmd restore      restore the original IDMan.exe + registry
::    IDM_Clean_Activate.cmd selftest     validate the patch engine
::    IDM_Clean_Activate.cmd diag         print a full diagnostic report
::    IDM_Clean_Activate.cmd watch        watch IDMan.exe for changes
::    IDM_Clean_Activate.cmd -Force       skip the automatic fallback install
::    IDM_Clean_Activate.cmd -NoNetwork   work offline (no downloads, no update check)
::
::  activate asks before updating an older IDM build. -Force never forces an
::  unknown binary; it only skips the automatic fallback install.
:: ===========================================================================

set "RC=1"
set "SCRIPT_DIR=%~dp0"
set "PS1=%SCRIPT_DIR%IDM_Clean_Activate.ps1"

if not exist "%PS1%" (
    echo.
    echo   ERROR: IDM_Clean_Activate.ps1 is missing.
    echo   Expected at: %PS1%
    echo.
    goto :hold
)

set "PSEXE="
for %%P in (powershell.exe) do if not defined PSEXE set "PSEXE=%%~$PATH:P"
if not defined PSEXE (
    echo.
    echo   ERROR: Windows PowerShell was not found.
    echo   This script needs Windows PowerShell 5.1 or newer.
    echo.
    goto :hold
)

"%PSEXE%" -NoProfile -ExecutionPolicy Bypass -File "%PS1%" %*
set "RC=%ERRORLEVEL%"

echo.
if not "%RC%"=="0" (
    echo   ------------------------------------------------------------
    echo    Finished with errors ^(exit code %RC%^).
    echo   Read the messages above, or open the log file it printed.
    echo   ------------------------------------------------------------
) else (
    echo   ------------------------------------------------------------
    echo    Finished successfully.
    echo   ------------------------------------------------------------
)

:hold
echo.
echo   Press any key to close this window...
pause >nul
endlocal & exit /b %RC%
