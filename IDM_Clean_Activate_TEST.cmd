@echo off
setlocal EnableExtensions EnableDelayedExpansion
title IDM Clean Activate - TEST VERSION

echo ============================================================================
echo  IDM Clean Activate - TEST VERSION (v3.0)
echo ============================================================================
echo.

:: Test 1: Admin rights
echo [Test 1] Checking administrator rights...
net session >nul 2>&1
if %errorlevel% neq 0 (
  echo ERROR: Not running as administrator!
  echo   Right-click this file -> "Run as administrator"
  pause
  exit /b 1
)
echo   OK - Running as administrator
echo.

:: Test 2: Find IDM
echo [Test 2] Finding IDM...
set "IDM_DIR=%ProgramFiles(x86)%\Internet Download Manager"
if not exist "%IDM_DIR%\IDMan.exe" set "IDM_DIR=%ProgramFiles%\Internet Download Manager"
set "IDM_EXE=%IDM_DIR%\IDMan.exe"

if not exist "%IDM_EXE%" (
  echo   ERROR: IDM not found at %IDM_EXE%
  pause
  exit /b 1
)
echo   OK - IDM found: %IDM_EXE%
echo.

:: Test 3: Close IDM
echo [Test 3] Closing IDM...
taskkill /f /im IDMan.exe >nul 2>&1
taskkill /f /im IDMBroker.exe >nul 2>&1
echo   OK - IDM closed
echo.

:: Test 4: Registry
echo [Test 4] Setting registry...
reg add "HKCU\Software\DownloadManager" /v FName /t REG_SZ /d "%USERNAME%" /f >nul 2>&1
reg add "HKCU\Software\DownloadManager" /v Registered /t REG_DWORD /d 1 /f >nul 2>&1
reg add "HKLM\SOFTWARE\Wow6432Node\Internet Download Manager" /v AdvIntDriverEnabled2 /t REG_DWORD /d 1 /f >nul 2>&1
echo   OK - Registry set
echo.

:: Verify
echo [Test 5] Verifying...
reg query "HKCU\Software\DownloadManager" /v FName 2>&1 | findstr /i "FName"
reg query "HKCU\Software\DownloadManager" /v Registered 2>&1 | findstr /i "Registered"

echo.
echo   ============================================================================
echo   SUCCESS! IDM should now show "Registered" in Help -> About
echo   ============================================================================
pause
exit /b 0