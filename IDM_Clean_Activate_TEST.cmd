@echo off
setlocal EnableExtensions EnableDelayedExpansion
title IDM Clean Activate - DEBUG VERSION

:: ============================================================================
::  IDM Clean Activate - DEBUG VERSION
::  Shows every step so you can see exactly where it stops
:: ============================================================================

echo ============================================================================
echo  IDM Clean Activate - DEBUG VERSION
echo ============================================================================
echo.

:: Test 1: Check admin rights
echo [TEST 1] Checking administrator rights...
net session >nul 2>&1
if %errorlevel% neq 0 (
  echo ERROR: Not running as administrator!
  echo   Right-click this file -> "Run as administrator"
  echo.
  pause
  exit /b 1
)
echo   OK - Running as administrator
pause
echo.

:: Test 2: Find IDM
echo [Test 2] Finding IDM...
set "IDM_DIR=%ProgramFiles(x86)%\Internet Download Manager"
if not exist "%IDM_DIR%\IDMan.exe" set "IDM_DIR=%ProgramFiles%\Internet Download Manager"
set "IDM_EXE=%IDM_DIR%\IDMan.exe"

if not exist "%IDM_EXE%" (
  echo   ERROR: IDM not found at %IDM_EXE%
  echo   Please install IDM first.
  pause
  exit /b 1
)
echo   OK - IDM found: %IDM_EXE%
pause
echo.

:: Test 3: Close IDM
echo [Test 3] Closing IDM...
taskkill /f /im IDMan.exe >nul 2>&1
taskkill /f /im IDMBroker.exe >nul 2>&1
echo   OK - IDM closed
pause
echo.

:: Test 4: Set registry
echo [Test 4] Setting registry values...
reg add "HKCU\Software\DownloadManager" /v FName /t REG_SZ /d "%USERNAME%" /f >nul 2>&1
reg add "HKCU\Software\DownloadManager" /v LName /t REG_SZ /d "" /f >nul 2>&1
reg add "HKCU\Software\DownloadManager" /v Registered /t REG_DWORD /d 1 /f >nul 2>&1
reg add "HKCU\Software\DownloadManager" /v tvfrdt /t REG_DWORD /d 0 /f >nul 2>&1
reg add "HKCU\Software\DownloadManager" /v radxcnt /t REG_DWORD /d 0 /f >nul 2>&1
reg add "HKCU\Software\DownloadManager" /v LstCheck /t REG_DWORD /d 0 /f >nul 2>&1
reg add "HKCU\Software\DownloadManager" /v LastCheckQU /t REG_DWORD /d 0 /f >nul 2>&1
reg add "HKLM\SOFTWARE\Wow6432Node\Internet Download Manager" /v AdvIntDriverEnabled2 /t REG_DWORD /d 1 /f >nul 2>&1
reg add "HKLM\SOFTWARE\Wow6432Node\Internet Download Manager" /v Registered /t REG_DWORD /d 1 /f >nul 2>&1
echo   OK - Registry values set
pause
echo.

:: Test 5: Verify
echo [Test 5] Verifying registry values...
reg query "HKCU\Software\DownloadManager" /v FName 2>&1 | findstr /i "FName"
reg query "HKCU\Software\DownloadManager" /v Registered 2>&1 | findstr /i "Registered"
reg query "HKLM\SOFTWARE\Wow6432Node\Internet Download Manager" /v AdvIntDriverEnabled2 2>&1 | findstr /i "AdvIntDriverEnabled2"
echo.
echo   ============================================================================
echo   SUCCESS! Check IDM Help -> About
echo   ============================================================================
pause
exit /b 0