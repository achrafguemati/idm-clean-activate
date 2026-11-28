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
::    4. Applies the open-source IDM Activation Script (qilaidev fork, GPL-3.0)
::       in freeze-trial mode, which keeps IDM usable without a serial.
::    5. Restarts IDM.
::
::  What this does NOT do:
::    - It does not run IDM_6.4x_Crack_v19.7.exe or v20.6.exe.
::    - It does not disable Windows Defender or any antivirus.
::    - It does not patch IDMan.exe or install a packed binary.
::
::  Source of the activation script (pinned commit):
::    https://github.com/qilaidev/IDM-Activation-Script-Chinese
::    commit 7918325a8875e4c5f7bdaae194d0a1acb8857e65
::    SHA256 AC05E42A41D186930DD9676F1B3502C29D1C6EA8003E17229632ED3185DC85AB
::
::  Usage:
::    IDM_Clean_Activate.cmd            Update + freeze trial + restart
::    IDM_Clean_Activate.cmd /act       Update + generated activation + restart
::    IDM_Clean_Activate.cmd /reset     Reset activation/trial + restart
::    IDM_Clean_Activate.cmd /noupdate  Skip the IDM update
::    IDM_Clean_Activate.cmd /yes       Auto-confirm quarantine of known-malware files
::    IDM_Clean_Activate.cmd /help      Show help
:: ============================================================================

set "MODE=freeze"
set "DO_UPDATE=1"
set "ASSUME_YES=0"
set "SHOW_HELP=0"

if not "%~1"=="" for %%A in (%*) do (
  if /i "%%A"=="/act" set "MODE=act"
  if /i "%%A"=="/reset" set "MODE=reset"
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

set "IAS_URL=https://raw.githubusercontent.com/qilaidev/IDM-Activation-Script-Chinese/7918325a8875e4c5f7bdaae194d0a1acb8857e65/IAS.cmd"
set "IAS_SHA=AC05E42A41D186930DD9676F1B3502C29D1C6EA8003E17229632ED3185DC85AB"
set "IAS=%WORK%\IAS.cmd"
set "SETUP=%WORK%\idm_setup.exe"
set "EXITCODE=0"

cls
echo ============================================================
echo  IDM Clean Update + Activation
echo ============================================================
echo  Installer:  official Tonec Inc. build (signature checked)
echo  Activation: open-source IDM Activation Script (freeze trial)
echo  Crack EXEs: not used
echo ============================================================
echo.

call :quarantine
call :mark "quarantine done"
call :check_idm
call :mark "check_idm done: !IDM_VER!"

if /i "%MODE%"=="reset" (
  call :run_activation
  call :restart_idm
  goto :done
)

if "%DO_UPDATE%"=="1" call :update_idm
call :run_activation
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

:run_activation
echo [2/3] Preparing the open-source activation script...
if not exist "%IDM_EXE%" (
  echo   IDM is not installed. Cannot activate.
  set "EXITCODE=2"
  echo.
  exit /b 2
)

::  IDM must be closed while the freeze script locks its registry state.
taskkill /f /im IDMan.exe >nul 2>&1
taskkill /f /im IDMBroker.exe >nul 2>&1

powershell -NoProfile -ExecutionPolicy Bypass -Command "$ProgressPreference='SilentlyContinue'; Invoke-WebRequest $env:IAS_URL -UseBasicParsing -TimeoutSec 60 -OutFile $env:IAS" >>"%LOG%" 2>&1
if errorlevel 1 (
  echo   Could not download the activation script. See: %LOG%
  set "EXITCODE=2"
  echo.
  exit /b 2
)
call :mark "activation: ias downloaded"

powershell -NoProfile -Command "(Get-FileHash $env:IAS -Algorithm SHA256).Hash" > "%WORK%\hash.txt" 2>nul
set "IAS_HASH="
set /p IAS_HASH=<"%WORK%\hash.txt"
if /i not "!IAS_HASH!"=="%IAS_SHA%" (
  echo   SHA256 mismatch. The activation script was not run.
  echo   Expected: %IAS_SHA%
  echo   Got:      !IAS_HASH!
  del /f /q "%IAS%" >nul 2>&1
  set "EXITCODE=2"
  echo.
  exit /b 2
)
call :mark "activation: hash ok"

::  GitHub serves the script blob with LF line endings, but cmd.exe needs CRLF.
::  Convert after the hash check so the pinned SHA256 still applies to the
::  downloaded bytes. The conversion is byte-level and keeps the GBK encoding.
echo   Normalizing line endings for cmd.exe...
powershell -NoProfile -Command "$p=$env:IAS; $b=[IO.File]::ReadAllBytes($p); $o=New-Object System.Collections.Generic.List[byte]; for($i=0;$i -lt $b.Length;$i++){ if($b[$i] -eq 10 -and ($i -eq 0 -or $b[$i-1] -ne 13)){ $o.Add(13) }; $o.Add($b[$i]) }; [IO.File]::WriteAllBytes($p,$o.ToArray())"
if errorlevel 1 (
  echo   Could not normalize the activation script.
  set "EXITCODE=2"
  echo.
  exit /b 2
)
powershell -NoProfile -Command "$b=[IO.File]::ReadAllBytes($env:IAS); for($i=0;$i -lt $b.Length;$i++){ if($b[$i] -eq 10 -and ($i -eq 0 -or $b[$i-1] -ne 13)){ exit 1 } }; exit 0"
if errorlevel 1 (
  echo   Line-ending check failed. The activation script was not run.
  set "EXITCODE=2"
  echo.
  exit /b 2
)
call :mark "activation: line endings normalized"

set "IAS_ARGS=/frz"
if /i "%MODE%"=="reset" set "IAS_ARGS=/res"
if /i "%MODE%"=="act" set "IAS_ARGS=/act"

::  The script cannot parse /log= paths that contain spaces; fall back to its
::  own default log location in that case.
set "IAS_LOG=%WORK%\ias.log"
if not "%WORK: =%"=="%WORK%" set "IAS_LOG="
set "IAS_LOGPARM="
if defined IAS_LOG set "IAS_LOGPARM=/log=!IAS_LOG!"

::  The script is GBK-encoded. Run it under code page 936 so cmd.exe does not
::  mistake GBK trail bytes for operators, then restore the previous code page.
set "OLDCP="
for /f "tokens=2 delims=:" %%c in ('chcp') do set "OLDCP=%%c"
set "OLDCP=%OLDCP: =%"
if not defined OLDCP set "OLDCP=437"

if /i "%MODE%"=="act" (
  echo   WARNING: Generated serial activation can trigger IDM's fake-serial
  echo            check. Freeze mode is the recommended clean option.
)

echo   Applying %MODE% (silent)...
call :run_ias %IAS_ARGS%
set "RC=!errorlevel!"
call :mark "activation: ias rc=!RC!"

if "!RC!"=="0" (
  echo   Activation script completed.
  echo.
  exit /b 0
)

echo   Activation script returned code !RC!.
if /i "%MODE%"=="freeze" (
  echo   Trying a clean reset followed by freeze...
  call :run_ias /res
  call :run_ias /frz
  set "RC=!errorlevel!"
)

if not "!RC!"=="0" if /i "%MODE%"=="freeze" (
  echo   Freeze failed. Trying generated activation as a last resort...
  call :run_ias /act
  set "RC=!errorlevel!"
)

if not "!RC!"=="0" (
  echo   Activation failed. IDM was updated but the trial was not frozen.
  echo   Check the logs in: %WORK%
  set "EXITCODE=2"
  echo.
  exit /b 2
)

echo   Activation completed after retry.
echo.
exit /b 0

:run_ias
chcp 936 >nul 2>&1
cmd /c ""%IAS%" %* /silent %IAS_LOGPARM%"
set "RC=!errorlevel!"
chcp %OLDCP% >nul 2>&1
exit /b !RC!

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
echo   /act           Update IDM, apply generated registration, restart IDM
echo   /reset         Reset IDM activation/trial, restart IDM
echo   /noupdate      Skip the IDM update
echo   /yes           Auto-confirm quarantine of the old crack files
echo   /help          Show this help
echo.
echo The default freeze mode is the recommended clean option. It does not
echo write a fake serial and does not patch IDMan.exe.
exit /b 0
