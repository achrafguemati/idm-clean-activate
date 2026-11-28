@echo off
setlocal EnableExtensions EnableDelayedExpansion
title IDM Clean Update + Activation

:: ============================================================================
::  IDM Clean Update + Activation
::
::  What this does:
::    1. Downloads the official IDM installer from Tonec Inc.
::    2. Verifies its Authenticode signature before running it.
::    3. Installs/updates IDM silently with /skipdlgs.
::    4. Applies a self-contained trial-freeze script. No third-party script,
::       no download, no fake serial, no binary patching.
::    5. Restarts IDM.
::
::  What this does NOT do:
::    - It does not run IDM_6.4x_Crack_v19.7.exe or v20.6.exe.
::    - It does not disable Windows Defender or any antivirus.
::    - It does not patch IDMan.exe or install a packed binary.
::    - It does not depend on any external activation script.
::
::  Usage:
::    IDM_Clean_Activate.cmd            Update + freeze trial + restart
::    IDM_Clean_Activate.cmd /reset     Unlock trial state + restart
::    IDM_Clean_Activate.cmd /noupdate  Skip the IDM update
::    IDM_Clean_Activate.cmd /yes       Auto-confirm quarantine of old files
::    IDM_Clean_Activate.cmd /help      Show help
:: ============================================================================

set "MODE=freeze"
set "DO_UPDATE=1"
set "ASSUME_YES=0"
set "SHOW_HELP=0"

if not "%~1"=="" for %%A in (%*) do (
  if /i "%%A"=="/reset" set "MODE=reset"
  if /i "%%A"=="/status" set "MODE=status"
  if /i "%%A"=="/noupdate" set "DO_UPDATE=0"
  if /i "%%A"=="/yes" set "ASSUME_YES=1"
  if /i "%%A"=="/help" set "SHOW_HELP=1"
  if /i "%%A"=="/?" set "SHOW_HELP=1"
)

if "%SHOW_HELP%"=="1" goto :usage

:: ---------------------------------------------------------------------------
::  Administrator check / self-elevation
:: ---------------------------------------------------------------------------
fltmc >nul 2>&1
if errorlevel 1 (
  echo Requesting administrator rights...
  if "%~1"=="" (
    powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -Verb RunAs" >nul 2>&1
  ) else (
    powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -ArgumentList '%*' -Verb RunAs" >nul 2>&1
  )
  exit /b
)

set "WORK=%LOCALAPPDATA%\IDM_Clean"
if not exist "%WORK%" mkdir "%WORK%" >nul 2>&1
if not exist "%WORK%" set "WORK=%TEMP%\IDM_Clean"
if not exist "%WORK%" mkdir "%WORK%" >nul 2>&1
set "LOG=%WORK%\idm_clean.log"

set "IDM_DIR=%ProgramFiles(x86)%\Internet Download Manager"
if not exist "%IDM_DIR%\IDMan.exe" set "IDM_DIR=%ProgramFiles%\Internet Download Manager"
set "IDM_EXE=%IDM_DIR%\IDMan.exe"

set "FREEZE=%WORK%\freeze.ps1"
set "SETUP=%WORK%\idm_setup.exe"
set "EXITCODE=0"

cls
echo ============================================================
echo  IDM Clean Update + Activation
echo ============================================================
echo  Installer:  official Tonec Inc. build (signature checked)
echo  Activation: self-contained trial freeze (no third-party script)
echo  Crack EXEs: not used
echo ============================================================
echo.

call :quarantine
call :mark "quarantine done"
call :check_idm
call :mark "check_idm done: !IDM_VER!"

if /i "%MODE%"=="status" (
  call :run_freeze
  goto :done
)

if /i "%MODE%"=="reset" (
  call :run_freeze
  call :restart_idm
  goto :done
)

if "%DO_UPDATE%"=="1" call :update_idm
call :run_freeze
call :restart_idm
goto :done

:: ===========================================================================
::  Subroutines
:: ===========================================================================

:mark
>>"%LOG%" echo [%DATE% %TIME%] %~1
exit /b 0

:quarantine
set "FOUND="
if exist "%~dp0IDM_6.4x_Crack_v19.7.exe" set "FOUND=1"
if exist "%~dp0IDM_6.4x_Crack_v20.6.exe" set "FOUND=1"
if exist "%~dp0Read me first.txt" set "FOUND=1"
if not defined FOUND exit /b 0

echo WARNING: Known-malware files were found next to this script:
if exist "%~dp0IDM_6.4x_Crack_v19.7.exe" echo   - IDM_6.4x_Crack_v19.7.exe  (encrypted binder, C2: dash.zintrack.com)
if exist "%~dp0IDM_6.4x_Crack_v20.6.exe" echo   - IDM_6.4x_Crack_v20.6.exe  (unsigned packed crack)
if exist "%~dp0Read me first.txt" echo   - Read me first.txt          (instructions to disable Defender)
echo.
if "%ASSUME_YES%"=="0" (
  choice /C YN /N /M "Move them to quarantine? [Y/N] "
  if errorlevel 2 (
    echo Skipped quarantine.
    echo.
    exit /b 0
  )
)

for /f "delims=" %%t in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd-HHmmss"') do set "TS=%%t"
set "QDIR=%USERPROFILE%\IDM_Crack_Quarantine\%TS%"
mkdir "%QDIR%" >nul 2>&1
if exist "%~dp0IDM_6.4x_Crack_v19.7.exe" move /y "%~dp0IDM_6.4x_Crack_v19.7.exe" "%QDIR%\" >nul 2>&1
if exist "%~dp0IDM_6.4x_Crack_v20.6.exe" move /y "%~dp0IDM_6.4x_Crack_v20.6.exe" "%QDIR%\" >nul 2>&1
if exist "%~dp0Read me first.txt" move /y "%~dp0Read me first.txt" "%QDIR%\" >nul 2>&1
echo Quarantined to: %QDIR%
echo.
exit /b 0

:check_idm
if exist "%IDM_EXE%" (
  call :get_idm_version
  echo Installed IDM: !IDM_VER!
) else (
  echo IDM is not installed. It will be installed now.
  set "IDM_VER="
)
echo.
exit /b 0

:get_idm_version
set "IDM_VER="
powershell -NoProfile -Command "if(Test-Path $env:IDM_EXE){(Get-Item $env:IDM_EXE).VersionInfo.FileVersion}" > "%WORK%\ver.txt" 2>nul
set /p IDM_VER=<"%WORK%\ver.txt"
exit /b 0

:update_idm
echo [1/3] Checking the latest official IDM installer...
call :mark "update: start"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$ProgressPreference='SilentlyContinue'; try { $h=Invoke-WebRequest 'https://www.internetdownloadmanager.com/download.html' -UseBasicParsing -TimeoutSec 30; $m=[regex]::Match($h.Content,'https://download\.internetdownloadmanager\.com/idman[0-9a-z]+\.exe'); if($m.Success){$m.Value} } catch { }" > "%WORK%\url.txt" 2>nul
set "INST_URL="
set /p INST_URL=<"%WORK%\url.txt"
if not defined INST_URL (
  echo   Could not read the download page. Using the known build-19 URL.
  set "INST_URL=https://download.internetdownloadmanager.com/idman643build19.exe"
)
call :mark "update: url=!INST_URL!"

echo %INST_URL% | findstr /i /b /c:"https://download.internetdownloadmanager.com/idman" >nul
if errorlevel 1 (
  echo   Unexpected download URL: %INST_URL%
  echo   Aborting the update for safety.
  set "EXITCODE=1"
  exit /b 1
)

powershell -NoProfile -ExecutionPolicy Bypass -Command "$u=$env:INST_URL; $m=[regex]::Match($u,'idman(\d)(\d{2})build(\d+)\.exe'); if(-not $m.Success){'UPDATE'; exit}; $latest=[version]('{0}.{1}.{2}' -f $m.Groups[1].Value,$m.Groups[2].Value,$m.Groups[3].Value); $p=$env:IDM_EXE; if(Test-Path $p){$v=(Get-Item $p).VersionInfo.FileVersion -split '[^0-9]+'; if($v.Count -ge 3){$cur=[version]($v[0..2] -join '.'); if($cur -ge $latest){'SKIP'; exit}}}; 'UPDATE'" > "%WORK%\verdict.txt" 2>nul
set "VERDICT="
set /p VERDICT=<"%WORK%\verdict.txt"
call :mark "update: verdict=!VERDICT!"
if /i "%VERDICT%"=="SKIP" (
  echo   IDM is already at the latest version.
  echo.
  exit /b 0
)

if exist "%SETUP%" (
  powershell -NoProfile -ExecutionPolicy Bypass -Command "$s=Get-AuthenticodeSignature $env:SETUP; if($s.Status -eq 'Valid' -and $s.SignerCertificate.Subject -match 'Tonec Inc'){exit 0}; exit 1"
  if not errorlevel 1 (
    echo   Using the already-downloaded verified installer.
    call :mark "update: using cached installer"
    goto :install_idm
  )
  echo   Cached installer is incomplete or invalid; deleting it.
  del /f /q "%SETUP%" >nul 2>&1
)

echo   Downloading: %INST_URL%
echo   (This can take a few minutes; progress is in the log.)
where curl.exe >nul 2>&1
if not errorlevel 1 (
  curl.exe -L --fail -sS --retry 3 --retry-delay 2 --connect-timeout 30 -o "%SETUP%" "%INST_URL%" >>"%LOG%" 2>&1
) else (
  powershell -NoProfile -ExecutionPolicy Bypass -Command "$ProgressPreference='SilentlyContinue'; Invoke-WebRequest $env:INST_URL -UseBasicParsing -TimeoutSec 300 -OutFile $env:SETUP" >>"%LOG%" 2>&1
)
if errorlevel 1 (
  echo   Download failed. See: %LOG%
  set "EXITCODE=1"
  echo.
  exit /b 1
)
call :mark "update: download done"

echo   Verifying Tonec Inc. Authenticode signature...
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s=Get-AuthenticodeSignature $env:SETUP; if($s.Status -ne 'Valid'){exit 1}; if($s.SignerCertificate.Subject -notmatch 'Tonec Inc'){exit 2}; exit 0"
if errorlevel 1 (
  echo   Signature verification FAILED. The installer was not run.
  del /f /q "%SETUP%" >nul 2>&1
  set "EXITCODE=1"
  echo.
  exit /b 1
)
call :mark "update: signature ok"

:install_idm
echo   Installing/updating IDM silently...
taskkill /f /im IDMan.exe >nul 2>&1
taskkill /f /im IDMBroker.exe >nul 2>&1
start /wait "" "%SETUP%" /skipdlgs
timeout /t 3 /nobreak >nul
taskkill /f /im IDMan.exe >nul 2>&1

if not exist "%IDM_EXE%" (
  echo   IDM executable was not found after installation.
  set "EXITCODE=1"
  echo.
  exit /b 1
)

call :get_idm_version
echo   Installed version: !IDM_VER!
echo.
exit /b 0

:run_freeze
if /i "%MODE%"=="status" (
  echo [2/3] Checking current freeze status...
) else (
  echo [2/3] Applying the self-contained trial freeze...
)
if not exist "%IDM_EXE%" (
  echo   IDM is not installed. Cannot activate.
  set "EXITCODE=2"
  echo.
  exit /b 2
)

::  IDM must be closed while the trial keys are being locked.
if /i not "%MODE%"=="status" (
  taskkill /f /im IDMan.exe >nul 2>&1
  taskkill /f /im IDMBroker.exe >nul 2>&1
)

if /i "%MODE%"=="status" (
  echo   Loading status checker...
) else (
  echo   Writing embedded activation script...
)
set "FREEZE_PATH=%FREEZE%"
set "B64FILE=%WORK%\freeze.b64"
if exist "%B64FILE%" del /f /q "%B64FILE%" >nul 2>&1
>>"%B64FILE%" echo cGFyYW0oCiAgICBbUGFyYW1ldGVyKE1hbmRhdG9yeT0kdHJ1ZSldCiAgICBbVmFsaWRhdGVTZXQoJ2ZyZWV6ZScsJ3Jlc2V0Jywnc3RhdHVzJyldCiAgICBbc3RyaW5nXSRNb2RlLAogICAgW3N0cmluZ10kTG9nRmlsZQopCgokRXJyb3JBY3Rpb25QcmVmZXJlbmNlID0gJ1NpbGVudGx5Q29udGludWUnCgpmdW5jdGlvbiBXcml0ZS1Mb2cgewogICAgcGFyYW0oW3N0cmluZ10kTWVzc2FnZSkKICAgICRsaW5lID0gJ1t7MH1dIHsxfScgLWYgKEdldC1EYXRlIC1Gb3JtYXQgJ3l5eXktTU0tZGQgSEg6bW06c3MnKSwgJE1lc3NhZ2UKICAgIFdyaXRlLU91dHB1dCAkbGluZQogICAgaWYgKCRMb2dGaWxlKSB7CiAgICAgICAgdHJ5IHsgQWRkLUNvbnRlbnQgLVBhdGggJExvZ0ZpbGUgLVZhbHVlICRsaW5lIC1FbmNvZGluZyBBU0NJSSAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZSB9IGNhdGNoIHsgfQogICAgfQp9CgojIEVuYWJsZSB0aGUgcHJpdmlsZWdlcyBuZWVkZWQgdG8gdGFrZSBvd25lcnNoaXAgb2YgbG9ja2VkIHJlZ2lzdHJ5IGtleXMuCkFkZC1UeXBlIEAiCnVzaW5nIFN5c3RlbTsKdXNpbmcgU3lzdGVtLlJ1bnRpbWUuSW50ZXJvcFNlcnZpY2VzOwpwdWJsaWMgY2xhc3MgSWRtUHJpdiB7CiAgICBbRGxsSW1wb3J0KCJhZHZhcGkzMi5kbGwiLCBTZXRMYXN0RXJyb3I9dHJ1ZSldCiAgICBwdWJsaWMgc3RhdGljIGV4dGVybiBib29sIE9wZW5Qcm9jZXNzVG9rZW4oSW50UHRyIGgsIHVpbnQgYWNjLCBvdXQgSW50UHRyIHRva2VuKTsKICAgIFtEbGxJbXBvcnQoImFkdmFwaTMyLmRsbCIsIFNldExhc3RFcnJvcj10cnVlKV0KICAgIHB1YmxpYyBzdGF0aWMgZXh0ZXJuIGJvb2wgTG9va3VwUHJpdmlsZWdlVmFsdWUoc3RyaW5nIGhvc3QsIHN0cmluZyBuYW1lLCBvdXQgbG9uZyBsdWlkKTsKICAgIFtEbGxJbXBvcnQoImFkdmFwaTMyLmRsbCIsIFNldExhc3RFcnJvcj10cnVlKV0KICAgIHB1YmxpYyBzdGF0aWMgZXh0ZXJuIGJvb2wgQWRqdXN0VG9rZW5Qcml2aWxlZ2VzKEludFB0ciB0b2tlbiwgYm9vbCBkaXNhYmxlQWxsLCByZWYgVE9LRU5fUFJJVklMRUdFUyBuZXdTdGF0ZSwgaW50IGxlbiwgSW50UHRyIHByZXYsIEludFB0ciByZXRMZW4pOwogICAgW0RsbEltcG9ydCgia2VybmVsMzIuZGxsIildCiAgICBwdWJsaWMgc3RhdGljIGV4dGVybiBJbnRQdHIgR2V0Q3VycmVudFByb2Nlc3MoKTsKICAgIFtEbGxJbXBvcnQoImtlcm5lbDMyLmRsbCIpXQogICAgcHVibGljIHN0YXRpYyBleHRlcm4gYm9vbCBDbG9zZUhhbmRsZShJbnRQdHIgaCk7CiAgICBbU3RydWN0TGF5b3V0KExheW91dEtpbmQuU2VxdWVudGlhbCldCiAgICBwdWJsaWMgc3RydWN0IExVSUQgeyBwdWJsaWMgdWludCBMb3c7IHB1YmxpYyBpbnQgSGlnaDsgfQogICAgW1N0cnVjdExheW91dChMYXlvdXRLaW5kLlNlcXVlbnRpYWwpXQogICAgcHVibGljIHN0cnVjdCBUT0tFTl9QUklWSUxFR0VTIHsgcHVibGljIGludCBDb3VudDsgcHVibGljIExVSUQgTHVpZDsgcHVibGljIGludCBBdHRyaWJ1dGVzOyB9CiAgICBwdWJsaWMgc3RhdGljIGJvb2wgRW5hYmxlKHN0cmluZyBuYW1lKSB7CiAgICAgICAgSW50UHRyIHRva2VuOwogICAgICAgIGlmICghT3BlblByb2Nlc3NUb2tlbihHZXRDdXJyZW50UHJvY2VzcygpLCAweDI4LCBvdXQgdG9rZW4pKSByZXR1cm4gZmFsc2U7CiAgICAgICAgbG9uZyBsdWlkOwogICAgICAgIGlmICghTG9va3VwUHJpdmlsZWdlVmFsdWUobnVsbCwgbmFtZSwgb3V0IGx1aWQpKSB7IENsb3NlSGFuZGxlKHRva2VuKTsgcmV0dXJuIGZhbHNlOyB9CiAgICAgICAgVE9LRU5fUFJJVklMRUdFUyB0cCA9IG5ldyBUT0tFTl9QUklWSUxFR0VTKCk7CiAgICAgICAgdHAuQ291bnQgPSAxOwogICAgICAgIHRwLkx1aWQuTG93ID0gKHVpbnQpbHVpZDsKICAgICAgICB0cC5MdWlkLkhpZ2ggPSAoaW50KShsdWlkID4+IDMyKTsKICAgICAgICB0cC5BdHRyaWJ1dGVzID0gMjsKICAgICAgICBib29sIG9rID0gQWRqdXN0VG9rZW5Qcml2aWxlZ2VzKHRva2VuLCBmYWxzZSwgcmVmIHRwLCAwLCBJbnRQdHIuWmVybywgSW50UHRyLlplcm8pOwogICAgICAgIENsb3NlSGFuZGxlKHRva2VuKTsKICAgICAgICByZXR1cm4gb2s7CiAgICB9Cn0KIkAKCmZvcmVhY2ggKCRwcml2IGluIEAoJ1NlVGFrZU93bmVyc2hpcFByaXZpbGVnZScsJ1NlQmFja3VwUHJpdmlsZWdlJywnU2VSZXN0b3JlUHJpdmlsZWdlJykpIHsKICAgIGlmICgtbm90IFtJZG1Qcml2XTo6RW5hYmxlKCRwcml2KSkgewogICAgICAgIFdyaXRlLUxvZyAiV0FSTklORzogY291bGQgbm90IGVuYWJsZSAkcHJpdiIKICAgIH0KfQoKIyBJRE0gaXMgMzItYml0LCBzbyBvbiA2NC1iaXQgV2luZG93cyBpdHMgdHJpYWwga2V5cyBsaXZlIHVuZGVyIFdPVzY0MzJOb2RlLgokYXJjaCA9IChHZXQtSXRlbVByb3BlcnR5IC1QYXRoICdIS0xNOlxTWVNURU1cQ3VycmVudENvbnRyb2xTZXRcQ29udHJvbFxTZXNzaW9uIE1hbmFnZXJcRW52aXJvbm1lbnQnKS5QUk9DRVNTT1JfQVJDSElURUNUVVJFCmlmICgkYXJjaCAtZXEgJ3g4NicpIHsKICAgICRjbHNpZFJlbCA9ICdTb2Z0d2FyZVxDbGFzc2VzXENMU0lEJwogICAgJGlkbVJlZyAgID0gJ0hLTE1cU09GVFdBUkVcSW50ZXJuZXQgRG93bmxvYWQg
>>"%B64FILE%" echo TWFuYWdlcicKfSBlbHNlIHsKICAgICRjbHNpZFJlbCA9ICdTb2Z0d2FyZVxDbGFzc2VzXFdPVzY0MzJOb2RlXENMU0lEJwogICAgJGlkbVJlZyAgID0gJ0hLTE1cU09GVFdBUkVcV293NjQzMk5vZGVcSW50ZXJuZXQgRG93bmxvYWQgTWFuYWdlcicKfQoKV3JpdGUtTG9nICJNb2RlPSRNb2RlICBDTFNJRD0kY2xzaWRSZWwiCgokcGFyZW50ID0gW01pY3Jvc29mdC5XaW4zMi5SZWdpc3RyeV06OkN1cnJlbnRVc2VyLk9wZW5TdWJLZXkoJGNsc2lkUmVsKQppZiAoJG51bGwgLWVxICRwYXJlbnQpIHsKICAgIFdyaXRlLUxvZyAiRVJST1I6IGNhbm5vdCBvcGVuIHBhcmVudCBDTFNJRCBrZXkiCiAgICBleGl0IDEKfQokZ3VpZE5hbWVzID0gQCgkcGFyZW50LkdldFN1YktleU5hbWVzKCkgfCBXaGVyZS1PYmplY3QgewogICAgJF8gLW1hdGNoICdeXHtbMC05QS1GYS1mXXs4fS1bMC05QS1GYS1mXXs0fS1bMC05QS1GYS1mXXs0fS1bMC05QS1GYS1mXXs0fS1bMC05QS1GYS1mXXsxMn1cfSQnCn0pCiRwYXJlbnQuQ2xvc2UoKQpXcml0ZS1Mb2cgIkdVSUQga2V5cyBmb3VuZDogJCgkZ3VpZE5hbWVzLkNvdW50KSIKCiMgRmluZCBrZXlzIHRoYXQgbG9vayBsaWtlIElETSB0cmlhbC1zdGF0ZSBrZXlzLiBBIGtleSB0aGF0IGlzIGFscmVhZHkgbG9ja2VkCiMgaXMgaW5jbHVkZWQgdG9vLCBzbyByZXBlYXRlZCBmcmVlemVzIGFuZCByZXNldHMgc3RheSBpZGVtcG90ZW50LgokY2FuZGlkYXRlcyA9IEAoKQpmb3JlYWNoICgkbmFtZSBpbiAkZ3VpZE5hbWVzKSB7CiAgICAkcGF0aCA9ICIkY2xzaWRSZWxcJG5hbWUiCiAgICAka2V5ID0gJG51bGwKICAgIHRyeSB7CiAgICAgICAgJGtleSA9IFtNaWNyb3NvZnQuV2luMzIuUmVnaXN0cnldOjpDdXJyZW50VXNlci5PcGVuU3ViS2V5KCRwYXRoKQogICAgICAgIGlmICgkbnVsbCAtZXEgJGtleSkgewogICAgICAgICAgICAkY2FuZGlkYXRlcyArPSAkbmFtZQogICAgICAgICAgICBXcml0ZS1Mb2cgIiAgJHtuYW1lfTogbG9ja2VkL3VucmVhZGFibGUgLT4gaW5jbHVkZWQiCiAgICAgICAgICAgIGNvbnRpbnVlCiAgICAgICAgfQogICAgICAgICRyZWFzb25zID0gQCgpCiAgICAgICAgJHZhbHVlTmFtZXMgPSBAKCRrZXkuR2V0VmFsdWVOYW1lcygpKQogICAgICAgICRzdWJOYW1lcyAgID0gQCgka2V5LkdldFN1YktleU5hbWVzKCkpCgogICAgICAgIGZvcmVhY2ggKCR2biBpbiAkdmFsdWVOYW1lcykgewogICAgICAgICAgICBpZiAoJHZuIC1tYXRjaCAnTURhdGF8TW9kZWx8c2NhbnNrfFRoZXJhZCcpIHsgJHJlYXNvbnMgKz0gJ21hcmtlcic7IGJyZWFrIH0KICAgICAgICB9CiAgICAgICAgaWYgKCRzdWJOYW1lcyAtY29udGFpbnMgJ1ZlcnNpb24nKSB7CiAgICAgICAgICAgICR2c3ViID0gJGtleS5PcGVuU3ViS2V5KCdWZXJzaW9uJykKICAgICAgICAgICAgaWYgKCRudWxsIC1uZSAkdnN1YikgewogICAgICAgICAgICAgICAgJGR2ID0gW3N0cmluZ10kdnN1Yi5HZXRWYWx1ZSgnJykKICAgICAgICAgICAgICAgIGlmICgkZHYgLW1hdGNoICdeXGQrJCcgLWFuZCAkc3ViTmFtZXMuQ291bnQgLWVxIDEpIHsgJHJlYXNvbnMgKz0gJ3ZlcnNpb24nIH0KICAgICAgICAgICAgICAgICR2c3ViLkNsb3NlKCkKICAgICAgICAgICAgfQogICAgICAgIH0KICAgICAgICAkZGVmID0gW3N0cmluZ10ka2V5LkdldFZhbHVlKCcnKQogICAgICAgIGlmICgkc3ViTmFtZXMuQ291bnQgLWVxIDAgLWFuZCAkdmFsdWVOYW1lcy5Db3VudCAtZXEgMCkgewogICAgICAgICAgICAkcmVhc29ucyArPSAnZW1wdHknCiAgICAgICAgfSBlbHNlaWYgKCRzdWJOYW1lcy5Db3VudCAtZXEgMCAtYW5kICgkZGVmIC1tYXRjaCAnXlxkKyQnIC1vciAkZGVmIC1tYXRjaCAnW1wrPV0nKSkgewogICAgICAgICAgICAkcmVhc29ucyArPSAnZGVmYXVsdCcKICAgICAgICB9CiAgICAgICAgJGtleS5DbG9zZSgpCiAgICAgICAgaWYgKCRyZWFzb25zLkNvdW50IC1ndCAwKSB7CiAgICAgICAgICAgICRjYW5kaWRhdGVzICs9ICRuYW1lCiAgICAgICAgICAgIFdyaXRlLUxvZyAiICAke25hbWV9OiAkKCRyZWFzb25zIC1qb2luICcsJykgLT4gaW5jbHVkZWQiCiAgICAgICAgfQogICAgfSBjYXRjaCB7CiAgICAgICAgaWYgKCRudWxsIC1uZSAka2V5KSB7IHRyeSB7ICRrZXkuQ2xvc2UoKSB9IGNhdGNoIHsgfSB9CiAgICAgICAgJGNhbmRpZGF0ZXMgKz0gJG5hbWUKICAgICAgICBXcml0ZS1Mb2cgIiAgJHtuYW1lfTogdW5yZWFkYWJsZSAtPiBpbmNsdWRlZCIKICAgIH0KfQpXcml0ZS1Mb2cgIkNhbmRpZGF0ZSBrZXlzOiAkKCRjYW5kaWRhdGVzLkNvdW50KSIKCmZ1bmN0aW9uIFVubG9jay1LZXkgewogICAgcGFyYW0oW3N0cmluZ10kUGF0aCkKICAgICRhZG1pbnMgPSBOZXctT2JqZWN0IFN5c3RlbS5TZWN1cml0eS5QcmluY2lwYWwuU2VjdXJpdHlJZGVudGlmaWVyKCdTLTEtNS0zMi01NDQnKQogICAgJHJzdyA9IFtNaWNyb3NvZnQuV2luMzIuUmVnaXN0cnlLZXlQZXJtaXNzaW9uQ2hlY2tdOjpSZWFkV3JpdGVTdWJUcmVlCiAgICAkdG8gID0gW1N5c3RlbS5TZWN1cml0eS5BY2Nlc3NDb250cm9sLlJlZ2lzdHJ5UmlnaHRzXTo6VGFrZU93bmVyc2hpcAogICAgJGNwICA9IFtTeXN0ZW0uU2VjdXJpdHkuQWNjZXNzQ29udHJvbC5SZWdpc3Ry
>>"%B64FILE%" echo eVJpZ2h0c106OkNoYW5nZVBlcm1pc3Npb25zCgogICAgJGtleSA9IFtNaWNyb3NvZnQuV2luMzIuUmVnaXN0cnldOjpDdXJyZW50VXNlci5PcGVuU3ViS2V5KCRQYXRoLCAkcnN3LCAkdG8pCiAgICBpZiAoJG51bGwgLWVxICRrZXkpIHsgdGhyb3cgImNhbm5vdCB0YWtlIG93bmVyc2hpcDogJFBhdGgiIH0KICAgICRhY2wgPSBOZXctT2JqZWN0IFN5c3RlbS5TZWN1cml0eS5BY2Nlc3NDb250cm9sLlJlZ2lzdHJ5U2VjdXJpdHkKICAgICRhY2wuU2V0T3duZXIoJGFkbWlucykKICAgICRrZXkuU2V0QWNjZXNzQ29udHJvbCgkYWNsKQoKICAgICRrZXkyID0gJGtleS5PcGVuU3ViS2V5KCcnLCAkcnN3LCAkY3ApCiAgICBpZiAoJG51bGwgLWVxICRrZXkyKSB7ICRrZXkuQ2xvc2UoKTsgdGhyb3cgImNhbm5vdCBjaGFuZ2UgcGVybWlzc2lvbnM6ICRQYXRoIiB9CiAgICAkYWNsMiA9IE5ldy1PYmplY3QgU3lzdGVtLlNlY3VyaXR5LkFjY2Vzc0NvbnRyb2wuUmVnaXN0cnlTZWN1cml0eQogICAgJHJ1bGUgPSBOZXctT2JqZWN0IFN5c3RlbS5TZWN1cml0eS5BY2Nlc3NDb250cm9sLlJlZ2lzdHJ5QWNjZXNzUnVsZSgkYWRtaW5zLCdGdWxsQ29udHJvbCcsJ0NvbnRhaW5lckluaGVyaXQnLCdOb25lJywnQWxsb3cnKQogICAgJGFjbDIuUmVzZXRBY2Nlc3NSdWxlKCRydWxlKQogICAgJGtleTIuU2V0QWNjZXNzQ29udHJvbCgkYWNsMikKICAgICRrZXkyLkNsb3NlKCkKICAgICRrZXkuQ2xvc2UoKQp9CgpmdW5jdGlvbiBMb2NrLUtleSB7CiAgICBwYXJhbShbc3RyaW5nXSRQYXRoKQogICAgJG5vYm9keSAgID0gTmV3LU9iamVjdCBTeXN0ZW0uU2VjdXJpdHkuUHJpbmNpcGFsLlNlY3VyaXR5SWRlbnRpZmllcignUy0xLTAtMCcpCiAgICAkZXZlcnlvbmUgPSBOZXctT2JqZWN0IFN5c3RlbS5TZWN1cml0eS5QcmluY2lwYWwuU2VjdXJpdHlJZGVudGlmaWVyKCdTLTEtMS0wJykKICAgICRyc3cgPSBbTWljcm9zb2Z0LldpbjMyLlJlZ2lzdHJ5S2V5UGVybWlzc2lvbkNoZWNrXTo6UmVhZFdyaXRlU3ViVHJlZQogICAgJHRvICA9IFtTeXN0ZW0uU2VjdXJpdHkuQWNjZXNzQ29udHJvbC5SZWdpc3RyeVJpZ2h0c106OlRha2VPd25lcnNoaXAKICAgICRjcCAgPSBbU3lzdGVtLlNlY3VyaXR5LkFjY2Vzc0NvbnRyb2wuUmVnaXN0cnlSaWdodHNdOjpDaGFuZ2VQZXJtaXNzaW9ucwoKICAgICRrZXkgPSBbTWljcm9zb2Z0LldpbjMyLlJlZ2lzdHJ5XTo6Q3VycmVudFVzZXIuT3BlblN1YktleSgkUGF0aCwgJHJzdywgJHRvKQogICAgaWYgKCRudWxsIC1lcSAka2V5KSB7IHRocm93ICJjYW5ub3QgdGFrZSBvd25lcnNoaXA6ICRQYXRoIiB9CiAgICAkYWNsID0gTmV3LU9iamVjdCBTeXN0ZW0uU2VjdXJpdHkuQWNjZXNzQ29udHJvbC5SZWdpc3RyeVNlY3VyaXR5CiAgICAkYWNsLlNldE93bmVyKCRub2JvZHkpCiAgICAka2V5LlNldEFjY2Vzc0NvbnRyb2woJGFjbCkKCiAgICAka2V5MiA9ICRrZXkuT3BlblN1YktleSgnJywgJHJzdywgJGNwKQogICAgaWYgKCRudWxsIC1lcSAka2V5MikgeyAka2V5LkNsb3NlKCk7IHRocm93ICJjYW5ub3QgY2hhbmdlIHBlcm1pc3Npb25zOiAkUGF0aCIgfQogICAgJGFjbDIgPSBOZXctT2JqZWN0IFN5c3RlbS5TZWN1cml0eS5BY2Nlc3NDb250cm9sLlJlZ2lzdHJ5U2VjdXJpdHkKICAgICRydWxlID0gTmV3LU9iamVjdCBTeXN0ZW0uU2VjdXJpdHkuQWNjZXNzQ29udHJvbC5SZWdpc3RyeUFjY2Vzc1J1bGUoJGV2ZXJ5b25lLCdGdWxsQ29udHJvbCcsJ0NvbnRhaW5lckluaGVyaXQnLCdOb25lJywnRGVueScpCiAgICAkYWNsMi5SZXNldEFjY2Vzc1J1bGUoJHJ1bGUpCiAgICAka2V5Mi5TZXRBY2Nlc3NDb250cm9sKCRhY2wyKQogICAgJGtleTIuQ2xvc2UoKQogICAgJGtleS5DbG9zZSgpCn0KCiR0cmlhbE5hbWVzID0gQCgnRk5hbWUnLCdMTmFtZScsJ1NlcmlhbCcsJ3R2ZnJkdCcsJ3JhZHhjbnQnLCdMc3RDaGVjaycsJ0xhc3RDaGVja1FVJykKJGRtUmVnID0gJ0hLQ1VcU29mdHdhcmVcRG93bmxvYWRNYW5hZ2VyJwoKaWYgKCRNb2RlIC1lcSAnc3RhdHVzJykgewogICAgV3JpdGUtTG9nICc9PT09PSBTVEFUVVMgPT09PT0nCiAgICAkaWRtRXhlID0gSm9pbi1QYXRoICR7ZW52OlByb2dyYW1GaWxlcyh4ODYpfSAnSW50ZXJuZXQgRG93bmxvYWQgTWFuYWdlclxJRE1hbi5leGUnCiAgICBpZiAoLW5vdCAoVGVzdC1QYXRoICRpZG1FeGUpKSB7ICRpZG1FeGUgPSBKb2luLVBhdGggJGVudjpQcm9ncmFtRmlsZXMgJ0ludGVybmV0IERvd25sb2FkIE1hbmFnZXJcSURNYW4uZXhlJyB9CiAgICBpZiAoVGVzdC1QYXRoICRpZG1FeGUpIHsKICAgICAgICBXcml0ZS1Mb2cgIklETSBpbnN0YWxsZWQ6ICQoKEdldC1JdGVtICRpZG1FeGUpLlZlcnNpb25JbmZvLkZpbGVWZXJzaW9uKSIKICAgIH0gZWxzZSB7CiAgICAgICAgV3JpdGUtTG9nICdJRE0gaW5zdGFsbGVkOiBOTycKICAgIH0KICAgICRwcm9jID0gR2V0LVByb2Nlc3MgLU5hbWUgSURNYW4gLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUKICAgIGlmICgkcHJvYykgeyBXcml0ZS1Mb2cgIklETSBydW5uaW5nOiBZRVMgKFBJRCAkKCRwcm9jLklkKSkiIH0gZWxzZSB7IFdyaXRlLUxvZyAnSURNIHJ1bm5pbmc6IE5PJyB9CgogICAgJGZsYWdPdXQgPSAmIHJlZy5l
>>"%B64FILE%" echo eGUgcXVlcnkgJGlkbVJlZyAvdiBBZHZJbnREcml2ZXJFbmFibGVkMiAyPiYxCiAgICBpZiAoJExBU1RFWElUQ09ERSAtZXEgMCAtYW5kICgoJGZsYWdPdXQgLWpvaW4gJyAnKSAtbWF0Y2ggJzB4MScpKSB7CiAgICAgICAgV3JpdGUtTG9nICdBZHZJbnREcml2ZXJFbmFibGVkMjogMScKICAgIH0gZWxzZSB7CiAgICAgICAgV3JpdGUtTG9nICdBZHZJbnREcml2ZXJFbmFibGVkMjogTk9UIFNFVCcKICAgIH0KCiAgICAkcHJlc2VudCA9IEAoKQogICAgZm9yZWFjaCAoJG4gaW4gJHRyaWFsTmFtZXMpIHsKICAgICAgICAkbnVsbCA9ICYgcmVnLmV4ZSBxdWVyeSAkZG1SZWcgL3YgJG4gMj4mMQogICAgICAgIGlmICgkTEFTVEVYSVRDT0RFIC1lcSAwKSB7ICRwcmVzZW50ICs9ICRuIH0KICAgIH0KICAgIGlmICgkcHJlc2VudC5Db3VudCAtZXEgMCkgewogICAgICAgIFdyaXRlLUxvZyAnVHJpYWwgdGltZXN0YW1wIHZhbHVlcyBpbiBIS0NVOiBOT05FJwogICAgfSBlbHNlIHsKICAgICAgICBXcml0ZS1Mb2cgIlRyaWFsIHRpbWVzdGFtcCB2YWx1ZXMgaW4gSEtDVTogJCgkcHJlc2VudCAtam9pbiAnLCAnKSAoSURNIHJlY3JlYXRlcyB0aGVzZSBhdCBzdGFydHVwOyB0aGUgQ0xTSUQgbG9ja3MgYXJlIHRoZSBmcmVlemUpIgogICAgfQoKICAgICRsb2NrZWQgPSAwCiAgICBmb3JlYWNoICgkbmFtZSBpbiAkY2FuZGlkYXRlcykgewogICAgICAgICRwYXRoID0gIiRjbHNpZFJlbFwkbmFtZSIKICAgICAgICAkayA9IFtNaWNyb3NvZnQuV2luMzIuUmVnaXN0cnldOjpDdXJyZW50VXNlci5PcGVuU3ViS2V5KCRwYXRoKQogICAgICAgIGlmICgkbnVsbCAtZXEgJGspIHsKICAgICAgICAgICAgJGxvY2tlZCsrCiAgICAgICAgICAgIFdyaXRlLUxvZyAiICAkbmFtZSA6IExPQ0tFRCIKICAgICAgICB9IGVsc2UgewogICAgICAgICAgICBXcml0ZS1Mb2cgIiAgJG5hbWUgOiBXUklUQUJMRSIKICAgICAgICAgICAgJGsuQ2xvc2UoKQogICAgICAgIH0KICAgIH0KICAgIFdyaXRlLUxvZyAiTG9ja2VkIENMU0lEIGtleXM6ICRsb2NrZWQgb2YgJCgkY2FuZGlkYXRlcy5Db3VudCkiCiAgICBpZiAoJGNhbmRpZGF0ZXMuQ291bnQgLWd0IDAgLWFuZCAkbG9ja2VkIC1lcSAkY2FuZGlkYXRlcy5Db3VudCkgewogICAgICAgIFdyaXRlLUxvZyAnUkVTVUxUOiBGUk9aRU4nCiAgICB9IGVsc2UgewogICAgICAgIFdyaXRlLUxvZyAnUkVTVUxUOiBOT1QgRlJPWkVOJwogICAgfQogICAgV3JpdGUtTG9nICdTVEFUVVNfRE9ORScKICAgIGV4aXQgMAp9CgojIENsb3NlIElETSBzbyBpdCBjYW5ub3QgcmV3cml0ZSB0cmlhbCBzdGF0ZSB3aGlsZSB3ZSB3b3JrLgpHZXQtUHJvY2VzcyAtTmFtZSBJRE1hbixJRE1Ccm9rZXIgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUgfCBTdG9wLVByb2Nlc3MgLUZvcmNlIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlCgppZiAoJE1vZGUgLWVxICdmcmVlemUnKSB7CiAgICAkYmFja3VwRGlyID0gSm9pbi1QYXRoICRlbnY6TE9DQUxBUFBEQVRBICdJRE1fQ2xlYW5cYmFja3VwJwogICAgTmV3LUl0ZW0gLUl0ZW1UeXBlIERpcmVjdG9yeSAtUGF0aCAkYmFja3VwRGlyIC1Gb3JjZSB8IE91dC1OdWxsCiAgICAkc3RhbXAgPSBHZXQtRGF0ZSAtRm9ybWF0ICd5eXl5TU1kZC1ISG1tc3MnCgogICAgJiByZWcuZXhlIGV4cG9ydCAkZG1SZWcgKEpvaW4tUGF0aCAkYmFja3VwRGlyICJEb3dubG9hZE1hbmFnZXItJHN0YW1wLnJlZyIpIC95IDI+JjEgfCBPdXQtTnVsbAogICAgJiByZWcuZXhlIGV4cG9ydCAkaWRtUmVnIChKb2luLVBhdGggJGJhY2t1cERpciAiSURNLUhLTE0tJHN0YW1wLnJlZyIpIC95IDI+JjEgfCBPdXQtTnVsbAogICAgV3JpdGUtTG9nICJSZWdpc3RyeSBiYWNrdXBzIHdyaXR0ZW4gdG8gJGJhY2t1cERpciIKCiAgICBmb3JlYWNoICgkbiBpbiAkdHJpYWxOYW1lcykgewogICAgICAgICYgcmVnLmV4ZSBkZWxldGUgJGRtUmVnIC92ICRuIC9mIDI+JjEgfCBPdXQtTnVsbAogICAgfQogICAgV3JpdGUtTG9nICJSZW1vdmVkIHRyaWFsIHZhbHVlcyBmcm9tICRkbVJlZyIKCiAgICAmIHJlZy5leGUgYWRkICRpZG1SZWcgL3YgQWR2SW50RHJpdmVyRW5hYmxlZDIgL3QgUkVHX0RXT1JEIC9kIDEgL2YgMj4mMSB8IE91dC1OdWxsCiAgICBXcml0ZS1Mb2cgIlNldCBBZHZJbnREcml2ZXJFbmFibGVkMj0xIgoKICAgIGZvcmVhY2ggKCRuYW1lIGluICRjYW5kaWRhdGVzKSB7CiAgICAgICAgJHBhdGggPSAiJGNsc2lkUmVsXCRuYW1lIgogICAgICAgIHRyeSB7CiAgICAgICAgICAgIFVubG9jay1LZXkgJHBhdGgKICAgICAgICAgICAgJiByZWcuZXhlIGV4cG9ydCAiSEtDVVwkY2xzaWRSZWxcJG5hbWUiIChKb2luLVBhdGggJGJhY2t1cERpciAiQ0xTSUQtJG5hbWUtJHN0YW1wLnJlZyIpIC95IDI+JjEgfCBPdXQtTnVsbAogICAgICAgICAgICBMb2NrLUtleSAkcGF0aAogICAgICAgICAgICB0cnkgewogICAgICAgICAgICAgICAgUmVtb3ZlLUl0ZW0gLVBhdGggIkhLQ1U6XCRjbHNpZFJlbFwkbmFtZSIgLVJlY3Vyc2UgLUZvcmNlIC1FcnJvckFjdGlvbiBTdG9wIHwgT3V0LU51bGwKICAgICAgICAgICAgICAgIFdyaXRlLUxvZyAiICAkbmFtZSA6IHJlbW92ZWQiCiAgICAgICAgICAgIH0gY2F0Y2ggewogICAg
>>"%B64FILE%" echo ICAgICAgICAgICAgV3JpdGUtTG9nICIgICRuYW1lIDogbG9ja2VkIgogICAgICAgICAgICB9CiAgICAgICAgfSBjYXRjaCB7CiAgICAgICAgICAgIFdyaXRlLUxvZyAiICAkbmFtZSA6IEVSUk9SICQoJF8uRXhjZXB0aW9uLk1lc3NhZ2UpIgogICAgICAgIH0KICAgIH0KICAgIFdyaXRlLUxvZyAnRlJFRVpFX0RPTkUnCiAgICBleGl0IDAKfQoKIyByZXNldCBtb2RlOiB1bmxvY2sgdGhlIHRyaWFsIGtleXMsIGNsZWFyIHRoZSBoZWxwZXIgZmxhZyBhbmQgdHJpYWwgdmFsdWVzCmZvcmVhY2ggKCRuYW1lIGluICRjYW5kaWRhdGVzKSB7CiAgICAkcGF0aCA9ICIkY2xzaWRSZWxcJG5hbWUiCiAgICB0cnkgewogICAgICAgIFVubG9jay1LZXkgJHBhdGgKICAgICAgICBXcml0ZS1Mb2cgIiAgJG5hbWUgOiB1bmxvY2tlZCIKICAgIH0gY2F0Y2ggewogICAgICAgIFdyaXRlLUxvZyAiICAkbmFtZSA6IEVSUk9SICQoJF8uRXhjZXB0aW9uLk1lc3NhZ2UpIgogICAgfQp9CiYgcmVnLmV4ZSBkZWxldGUgJGlkbVJlZyAvdiBBZHZJbnREcml2ZXJFbmFibGVkMiAvZiAyPiYxIHwgT3V0LU51bGwKZm9yZWFjaCAoJG4gaW4gJHRyaWFsTmFtZXMpIHsKICAgICYgcmVnLmV4ZSBkZWxldGUgJGRtUmVnIC92ICRuIC9mIDI+JjEgfCBPdXQtTnVsbAp9CldyaXRlLUxvZyAnUkVTRVRfRE9ORScKZXhpdCAwCg==

powershell -NoProfile -Command "$t=[IO.File]::ReadAllText($env:B64FILE) -replace '\r','' -replace '\n',''; $b=[Convert]::FromBase64String($t); [IO.File]::WriteAllBytes($env:FREEZE_PATH,$b)" >>"%LOG%" 2>&1
if errorlevel 1 (
  echo   Could not write the activation script. See: %LOG%
  set "EXITCODE=2"
  echo.
  exit /b 2
)
if not exist "%FREEZE%" (
  echo   Activation script was not created.
  set "EXITCODE=2"
  echo.
  exit /b 2
)
call :mark "activation: script written"

set "FMODE=freeze"
if /i "%MODE%"=="reset" set "FMODE=reset"
if /i "%MODE%"=="status" set "FMODE=status"
if /i "%FMODE%"=="status" (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%FREEZE%" -Mode status -LogFile "%WORK%\freeze.log"
) else (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%FREEZE%" -Mode %FMODE% -LogFile "%WORK%\freeze.log" >>"%LOG%" 2>&1
)
set "RC=%errorlevel%"
call :mark "activation: rc=%RC%"

if "%RC%"=="0" (
  if /i "%FMODE%"=="status" (
    echo   Status report also saved to %WORK%\freeze.log
    echo.
    exit /b 0
  )
  if /i "%FMODE%"=="freeze" (
    echo   Trial frozen successfully.
  ) else (
    echo   Trial state unlocked.
  )
  echo.
  exit /b 0
)

echo   Activation failed with code %RC%. See: %WORK%\freeze.log
set "EXITCODE=2"
echo.
exit /b 2

:restart_idm
echo [3/3] Restarting IDM...
call :mark "restart: begin"
if exist "%IDM_EXE%" (
  taskkill /f /im IDMan.exe >nul 2>&1
  start "" "%IDM_EXE%" >nul 2>&1
  echo   IDM started.
) else (
  echo   IDM executable not found; cannot restart.
)
echo.
exit /b 0

:done
echo ============================================================
if "%EXITCODE%"=="0" (
  echo  Done.
) else (
  echo  Finished with errors. Exit code: %EXITCODE%
)
echo  Logs: %WORK%
echo ============================================================
if "%ASSUME_YES%"=="0" pause
exit /b %EXITCODE%

:usage
echo Usage: %~nx0 [options]
echo.
echo   (no options)   Update IDM, freeze the 30-day trial, restart IDM
echo   /reset         Unlock the trial state, restart IDM
echo   /status        Show current freeze state (no changes)
echo   /noupdate      Skip the IDM update
echo   /yes           Auto-confirm quarantine of the old crack files
echo   /help          Show this help
echo.
echo The default freeze mode keeps IDM usable without a fake serial and
echo without patching IDMan.exe. No external activation script is used.
exit /b 0
