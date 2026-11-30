@echo off
setlocal EnableExtensions EnableDelayedExpansion
title IDM Clean Activate - Simple Version

:: ============================================================================
::  IDM Clean Activate - Simple Working Version
:: ============================================================================

echo ============================================================================
echo  IDM Clean Activate - Simple Version
echo ============================================================================
echo.

:: Check admin rights
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo ERROR: This script requires Administrator rights!
    echo Right-click this file and select "Run as administrator"
    pause
    exit /b 1
)

echo [OK] Running as Administrator
echo.

:: Find IDM
set "IDM_DIR=%ProgramFiles(x86)%\Internet Download Manager"
if not exist "%IDM_DIR%\IDMan.exe" set "IDM_DIR=%ProgramFiles%\Internet Download Manager"
set "IDM_EXE=%IDM_DIR%\IDMan.exe"

if not exist "%IDM_EXE%" (
    echo ERROR: IDM not found!
    echo Checked: %IDM_DIR%
    pause
    exit /b 1
)

echo [OK] IDM found: %IDM_EXE%
echo.

:: Close IDM if running
taskkill /f /im IDMan.exe >nul 2>&1
taskkill /f /im IDMBroker.exe >nul 2>&1
echo [OK] IDM processes closed
echo.

:: Apply registry
echo Applying registry registration...

reg add "HKCU\Software\DownloadManager" /v FName /t REG_SZ /d "%USERNAME%" /f >nul 2>&1
reg add "HKCU\Software\DownloadManager" /v LName /t REG_SZ /d "" /f >nul 2>&1
reg add "HKCU\Software\DownloadManager" /v Registered /t REG_DWORD /d 1 /f >nul 2>&1
reg add "HKCU\Software\DownloadManager" /v tvfrdt /t REG_DWORD /d 0 /f >nul 2>&1
reg add "HKCU\Software\DownloadManager" /v radxcnt /t REG_DWORD /d 0 /f >nul 2>&1
reg add "HKCU\Software\DownloadManager" /v LstCheck /t REG_DWORD /d 0 /f >nul 2>&1
reg add "HKCU\Software\DownloadManager" /v LastCheckQU /t REG_DWORD /d 0 /f >nul 2>&1
reg add "HKLM\SOFTWARE\Wow6432Node\Internet Download Manager" /v AdvIntDriverEnabled2 /t REG_DWORD /d 1 /f 2>&1
reg add "HKLM\SOFTWARE\Wow6432Node\Internet Download Manager" /v Registered /t REG_DWORD /d 1 /f >nul 2>&1

echo [OK] Registry values set
echo.

:: Verify
reg query "HKCU\Software\DownloadManager" /v FName 2>&1 | findstr /i "FName"
reg query "HKCU\Software\DownloadManager" /v Registered 2>&1 | findstr /i "Registered"
reg query "HKLM\SOFTWARE\Wow6432Node\Internet Download Manager" /v AdvIntDriverEnabled2 2>&1 | findstr /i "AdvIntDriverEnabled2"

echo.
echo [SUCCESS] Registration applied!
echo.
echo Next steps:
echo   1. Start IDM
echo   2. Go to Help -> About
echo   3. Should show "Registered" with no "Trial" label
echo.
pause
exit /b 0