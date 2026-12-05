@echo off
setlocal EnableExtensions
title IDM Clean Activate v3.7

:: ===========================================================================
::  IDM Clean Activate v3.7
::  Self-contained IDM lifetime activation (no third-party crack executable).
::
::  Usage:
::    IDM_Clean_Activate.cmd              activate (default)
::    IDM_Clean_Activate.cmd status       show current state
::    IDM_Clean_Activate.cmd restore      restore the original IDMan.exe
::    IDM_Clean_Activate.cmd selftest     validate the patch engine
::    IDM_Clean_Activate.cmd -Force       patch a non-standard IDM build
:: ===========================================================================

set "SCRIPT_DIR=%~dp0"
set "PS1=%SCRIPT_DIR%IDM_Clean_Activate.ps1"

if not exist "%PS1%" (
    echo.
    echo   ERROR: IDM_Clean_Activate.ps1 is missing.
    echo   Expected at: %PS1%
    echo.
    goto :hold
)

where powershell >nul 2>&1
if errorlevel 1 (
    echo.
    echo   ERROR: Windows PowerShell was not found.
    echo.
    goto :hold
)

powershell -NoProfile -ExecutionPolicy Bypass -File "%PS1%" %*
set "RC=%ERRORLEVEL%"

echo.
if not "%RC%"=="0" (
    echo   ------------------------------------------------------------
    echo    Finished with errors ^(exit code %RC%^).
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
