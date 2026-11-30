@echo off
setlocal EnableExtensions EnableDelayedExpansion
title IDM Clean Activation - Complete

echo ============================================================
echo  IDM Clean Lifetime Activation
echo ============================================================
echo.

:: Close IDM completely
echo   Closing IDM completely...
taskkill /f /im IDMan.exe >nul 2>&1
taskkill /f /im IDMBroker.exe >nul 2>&1
timeout /t 3 /nobreak >nul
taskkill /f /im IDMan.exe >nul 2>&1
taskkill /f /im IDMBroker.exe >nul 2>&1
echo   IDM closed.
echo.

:: Check if IDMan.exe exists
set "IDM_DIR=%ProgramFiles(x86)%\Internet Download Manager"
if not exist "%IDM_DIR%\IDMan.exe" set "IDM_DIR=%ProgramFiles%\Internet Download Manager"
set "IDM_EXE=%IDM_DIR%\IDMan.exe"

if not exist "%IDM_EXE%" (
  echo ERROR: IDM not found at %IDM_EXE%
  echo Please install IDM first.
  pause
  exit /b 1
)

echo   IDM found at: %IDM_EXE%

:: Restore from backup if available
set "BAK=%IDM_DIR%\IDMan.exe.BAK"
if exist "%BAK%" (
  echo   Restoring IDMan.exe from backup...
  copy "%BAK%" "%IDM_EXE%" >nul 2>&1
  if errorlevel 1 (
    echo   WARNING: Could not restore from backup
  ) else (
    echo   Backup restored.
  )
) else (
  echo   No backup found - using current IDMan.exe
)

:: Apply binary patches to IDMan.exe
echo   Patching IDMan.exe binary (crack method)...
powershell -NoProfile -ExecutionPolicy Bypass -Command "
\$p = '%IDM_EXE%'
\$b = [System.IO.File]::ReadAllBytes(\$p)
\$patched = 0

# Code patches from crack EXE analysis
\$patches = @(
  @{off=0x00000158; vals=@(0x87,0xE5)},
  @{off=0x00000199; vals=@(0x00,0x00,0x00,0x00,0x00)},
  @{off=0x0002D53D; vals=@(0x33)},
  @{off=0x0004C4F0; vals=@(0xB8,0xFF,0xFF,0xFF,0xFF,0xC0,0x7F,0x0F,0x90)},
  @{off=0x000545B8; vals=@(0xEB)},
  @{off=0x00074C20; vals=@(0xC3)},
  @{off=0x000756C0; vals=@(0xC3)},
  @{off=0x0007B9D0; vals=@(0xC3)},
  @{off=0x0007C820; vals=@(0xC3)},
  @{off=0x00083440; vals=@(0xC3)},
  @{off=0x00084240; vals=@(0xC3)},
  @{off=0x0009184C; vals=@(0x90,0xE9)},
  @{off=0x000F813E; vals=@(0xEB)},
  @{off=0x00132AD0; vals=@(0xC3)},
  @{off=0x003F6724; vals=@(0x00,0xFF,0xFF,0xFF,0xFF,0x7F)}
)

foreach (\$p in \$patches) {
  for (\$j = 0; \$j -lt \$p.vals.Count; \$j++) {
    \$b[\$p.off + \$j] = \$p.vals[\$j]
    \$patched++
  }
}

# String patches
\$searchBytes = [System.Text.Encoding]::ASCII.GetBytes('Trial')
\$replaceBytes = [System.Text.Encoding]::ASCII.GetBytes('Full ')
for (\$i = 0; \$i -le (\$b.Length - \$searchBytes.Length); \$i++) {
  \$match = \$true
  for (\$j = 0; \$j -lt \$searchBytes.Length; \$j++) {
    if (\$b[\$i + \$j] -ne \$searchBytes[\$j]) { \$match = \$false; break }
  }
  if (\$match) {
    for (\$j = 0; \$j -lt \$replaceBytes.Length; \$j++) { \$b[\$i + \$j] = \$replaceBytes[\$j] }
    \$patched++
    \$i += \$searchBytes.Length - 1
  }
}

[System.IO.File]::WriteAllBytes(\$p, \$b)
Write-Output 'Binary patch complete: ' \$patched ' bytes patched'
" 2>&1

echo.

:: Apply registry registration
echo   Applying registry registration...
powershell -NoProfile -ExecutionPolicy Bypass -Command "
\$userName = [System.Environment]::UserName
\$dmReg = 'HKCU:\Software\DownloadManager'
\$idmReg = 'HKLM:\SOFTWARE\Wow6432Node\Internet Download Manager'

# Clear all trial/registration values
\$names = @('FName','LName','Serial','tvfrdt','radxcnt','LstCheck','LastCheckQU','idmvers','Registered')
foreach (\$n in \$names) { reg.exe delete \$dmReg /v \$n /f 2>\$null }

# Set registration data (matching crack EXE)
reg.exe add \$dmReg /v FName /t REG_SZ /d \$userName /f 2>\$null
reg.exe add \$dmReg /v LName /t REG_SZ /d '' /f 2>\$null
reg.exe add \$dmReg /v idmvers /t REG_SZ /d 'v6.43b19 Trial' /f 2>\$null
reg.exe add \$dmReg /v Registered /t REG_DWORD /d 1 /f 2>\$null

reg.exe add \$idmReg /v AdvIntDriverEnabled2 /t REG_DWORD /d 1 /f 2>\$null
reg.exe add \$idmReg /v Registered /t REG_DWORD /d 1 /f 2>\$null

Write-Output 'Registry registration applied.'
" 2>&1

echo.
echo ============================================================
echo  Activation Complete!
echo ============================================================
echo.
echo  IDMan.exe has been patched (binary + registry).
echo  FName = %USERNAME%
echo  LName = (empty)
echo  Registered = 1
echo  AdvIntDriverEnabled2 = 1
echo.
echo  Now start IDM and check Help -> About
echo.
pause
