@echo off
setlocal EnableExtensions EnableDelayedExpansion
title IDM Clean Activate - DEBUG MODE

:: ============================================================================
::  IDM Clean Activate - DEBUG VERSION
::  This version shows all errors so we can fix them
:: ============================================================================

echo ============================================================================
echo  IDM Clean Activate v2.0 - DEBUG MODE
echo ============================================================================
echo.

:: Check if IDM exists
set "IDM_DIR=%ProgramFiles(x86)%\Internet Download Manager"
if not exist "%IDM_DIR%\IDMan.exe" set "IDM_DIR=%ProgramFiles%\Internet Download Manager"
set "IDM_EXE=%IDM_DIR%\IDMan.exe"

if not exist "%IDM_EXE%" (
  echo   ERROR: IDM executable not found at:
  echo   %IDM_EXE%
  echo   Please install IDM first.
  pause
  exit /b 1
)

echo   IDM found: %IDM_EXE%
echo.

:: Test 1: Check PowerShell works
echo   Test 1: Testing PowerShell...
powershell -NoProfile -Command "Write-Output 'PowerShell works!'"
if errorlevel 1 (
  echo   ERROR: PowerShell failed!
  pause
  exit /b 1
)
echo   PowerShell OK.
echo.

:: Test 2: Check if IDM is running
echo   Test 2: Checking if IDM is running...
tasklist /fi "imagename eq IDMan.exe" 2>&1 | findstr /i "IDMan" >nul
if errorlevel 1 (
  echo   IDM is NOT running (good - we'll start it)
) else (
  echo   IDM IS running - please close it first!
  pause
  exit /b 1
)
echo.

:: Test 3: Test base64 patching in PowerShell
echo   Test 3: Testing PowerShell memory patching...
powershell -NoProfile -ExecutionPolicy Bypass -Command "
  \$path = '%IDM_EXE%'
  \$bytes = [System.IO.File]::ReadAllBytes(\$path)
  Write-Output 'IDMan.exe size: ' \$bytes.Length 'bytes'
  \$trial = [System.Text.Encoding]::ASCII.GetBytes('Trial')
  \$count = 0
  for (\$i = 0; \$i -le (\$bytes.Length - \$trialBytes.Length); \$i++) {
    \$m = \$true
    for (\$j = 0; \$j -lt \$trialBytes.Length; \$j++) {
      if (\$bytes[\$i + \$j] -ne \$trialBytes[\$j]) { \$m = \$false; break }
    }
    if (\$m) { \$count++ }
  }
  Write-Output 'Trial strings found: ' \$count
" 2>&1
if errorlevel 1 (
  echo   ERROR: PowerShell script failed!
  pause
  exit /b 1
)
echo.

echo   ============================================================================
echo   All tests passed!
echo   Now applying patch...
echo   ============================================================================
echo.

:: Apply the patch
echo   Patching IDMan.exe IN MEMORY...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dpn0.ps1" -Mode patch -ExePath "%IDM_EXE%" -LogFile "%WORK%\patch.log"
if errorlevel 1 (
  echo.
  echo   ERROR: Patch failed!
  pause
  exit /b 2
)

echo.
echo   Applying registry registration...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dpn0.ps1" -Mode register -ExePath "%IDM_EXE%" -LogFile "%WORK%\freeze.log"
if errorlevel 1 (
  echo   Warning: Registration failed! Error: %errorlevel%
)

echo.
echo   ============================================================================
echo   DONE! Check IDM Help -> About
echo   ============================================================================
pause
exit /b 0

:usage
echo Usage: %~nx0 [options]
echo.
echo   (no options)   Apply lifetime registration
echo   /status        Show current activation state
echo   /help          Show this help
echo.
exit /b 0