#!/usr/bin/env powershell
#===============================================================================
# IDM Clean Activate - PowerShell Activation Script
# Version: 2.0
# Description: Binary patches IDMan.exe and sets registry for lifetime activation
# Usage: IDM_Clean_Activate.ps1 -Mode register|freeze|reset|status -ExePath <path> -LogFile <path>
#===============================================================================

param(
    [Parameter(Mandatory=$true)]
    [ValidateSet('freeze','register','reset','status','patch')]
    [string]$Mode,
    [string]$LogFile,
    [string]$ExePath
)

$ErrorActionPreference = 'SilentlyContinue'

function Write-Log {
    param([string]$Message)
    $line = "[{0}] {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $Message
    Write-Output $line
    if ($LogFile) {
        try { Add-Content -Path $LogFile -Value $line -Encoding ASCII -ErrorAction SilentlyContinue } catch { }
    }
}

# Enable privileges needed for registry operations
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class IdmPriv {
    [DllImport("advapi32.dll", SetLastError=true)]
    public static extern bool OpenProcessToken(IntPtr h, uint acc, out IntPtr token);
    [DllImport("advapi32.dll", SetLastError=true)]
    public static extern bool LookupPrivilegeValue(string host, string name, out long luid);
    [DllImport("advapi32.dll", SetLastError=true)]
    public static extern bool AdjustTokenPrivileges(IntPtr token, bool disableAll, ref TOKEN_PRIVILEGES newState, int len, IntPtr prev, IntPtr retLen);
    [DllImport("kernel32.dll")]
    public static extern IntPtr GetCurrentProcess();
    [DllImport("kernel32.dll")]
    public static extern bool CloseHandle(IntPtr h);
    [StructLayout(LayoutKind.Sequential)]
    public struct LUID { public uint Low; public int High; }
    [StructLayout(LayoutKind.Sequential)]
    public struct TOKEN_PRIVILEGES { public int Count; public LUID Luid; public int Attributes; }
    public static bool Enable(string name) {
        IntPtr token;
        if (!OpenProcessToken(GetCurrentProcess(), 0x28, out token)) return false;
        long luid;
        if (!LookupPrivilegeValue(null, name, out luid)) { CloseHandle(token); return false; }
        TOKEN_PRIVILEGES tp = new TOKEN_PRIVILEGES();
        tp.Count = 1;
        tp.Luid.Low = (uint)luid;
        tp.Luid.High = (int)(luid >> 32);
        tp.Attributes = 2;
        bool ok = AdjustTokenPrivileges(token, false, ref tp, 0, IntPtr.Zero, IntPtr.Zero);
        CloseHandle(token);
        return ok;
    }
}
"@

foreach ($priv in @('SeTakeOwnershipPrivilege','SeBackupPrivilege','SeRestorePrivilege')) {
    if (-not [IdmPriv]::Enable($priv)) {
        Write-Log "WARNING: could not enable $priv"
    }
}

# IDM registry paths
$arch = (Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment').PROCESSOR_ARCHITECTURE
if ($arch -eq 'x86') {
    $idmReg = 'HKLM:\SOFTWARE\Internet Download Manager'
} else {
    $idmReg = 'HKLM:\SOFTWARE\Wow6432Node\Internet Download Manager'
}
$dmReg = 'HKCU:\Software\DownloadManager'

# ===== PATCH MODE: binary patch IDMan.exe =====
if ($Mode -eq 'patch') {
    if (-not $ExePath -or -not (Test-Path $ExePath)) {
        Write-Log "ERROR: Executable path not found: $ExePath"
        exit 1
    }
    Write-Log "Patching binary: $ExePath"
    $bytes = [System.IO.File]::ReadAllBytes($ExePath)
    
    function Patch-String($bytes, $search, $replace) {
        $searchBytes = [System.Text.Encoding]::ASCII.GetBytes($search)
        $replaceBytes = [System.Text.Encoding]::ASCII.GetBytes($replace)
        $count = 0
        for ($i = 0; $i -le ($bytes.Length - $searchBytes.Length); $i++) {
            $match = $true
            for ($j = 0; $j -lt $searchBytes.Length; $j++) {
                if ($bytes[$i + $j] -ne $searchBytes[$j]) { $match = $false; break }
            }
            if ($match) {
                for ($j = 0; $j -lt $replaceBytes.Length; $j++) { $bytes[$i + $j] = $replaceBytes[$j] }
                $count++
                $i += $searchBytes.Length - 1
            }
        }
        return $count
    }
    
    $total = 0
    # Code patches from crack EXE analysis
    $patches = @(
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
    foreach ($p in $patches) {
        for ($j = 0; $j -lt $p.vals.Count; $j++) {
            $bytes[$p.off + $j] = $p.vals[$j]
            $total++
        }
        Write-Log "  Patched offset 0x$($p.off.ToString('X8'))"
    }
    
    $strCount = Patch-String $bytes 'Trial' 'Full '
    Write-Log "  Patched $strCount occurrence(s) of 'Trial' -> 'Full '"
    
    [System.IO.File]::WriteAllBytes($ExePath, $bytes)
    Write-Log "Binary patch complete: $total code bytes + $strCount string(s) patched"
    exit 0
}

# Close IDM so it cannot rewrite trial state while we work
Get-Process -Name IDMan,IDMBroker -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue

# Unlock any CLSID keys locked by previous runs
try {
    $clsidRel = 'Software\Classes\WOW6432Node\CLSID'
    $parent = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($clsidRel)
    if ($parent) {
        $guidKeys = @($parent.GetSubKeyNames() | Where-Object {
            $_ -match '^\{[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}\}$'
        })
        $parent.Close()
        foreach ($name in $guidKeys) {
            $path = "$clsidRel\$name"
            try {
                $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($path,
                    [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree,
                    [System.Security.AccessControl.RegistryRights]::TakeOwnership)
                if ($null -eq $key) { continue }
                $acl = New-Object System.Security.AccessControl.RegistrySecurity
                $acl.SetOwner([System.Security.Principal.SecurityIdentifier]'S-1-1-0')
                $key.SetAccessControl($acl)
                $key2 = $key.OpenSubKey('',
                    [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree,
                    [System.Security.AccessControl.RegistryRights]::ChangePermissions)
                if ($key2) {
                    $acl2 = New-Object System.Security.AccessControl.RegistrySecurity
                    $rule = New-Object System.Security.AccessControl.RegistryAccessRule(
                        [System.Security.Principal.SecurityIdentifier]'S-1-1-0',
                        'FullControl','ContainerInherit','None','Allow')
                    $acl2.SetAccessRule($rule)
                    $key2.SetAccessControl($acl2)
                    $key2.Close()
                }
                $key.Close()
            } catch { }
        }
    }
} catch { }

if ($Mode -eq 'status') {
    Write-Log "===== STATUS ====="
    $idmExe = Join-Path ${env:ProgramFiles(x86)} 'Internet Download Manager\IDMan.exe'
    if (-not (Test-Path $idmExe)) { $idmExe = Join-Path $env:ProgramFiles 'Internet Download Manager\IDMan.exe' }
    if (Test-Path $idmExe) {
        Write-Log "IDM installed: $((Get-Item $idmExe).VersionInfo.FileVersion)"
    } else {
        Write-Log 'IDM installed: NO'
    }
    $proc = Get-Process -Name IDMan -ErrorAction SilentlyContinue
    if ($proc) { Write-Log "IDM running: YES (PID $($proc.Id))" } else { Write-Log 'IDM running: NO' }
    $flagOut = & reg.exe query $idmReg /v AdvIntDriverEnabled2 2>&1
    if ($LASTEXITCODE -eq 0 -and (($flagOut -join ' ') -match '0x1')) {
        Write-Log 'AdvIntDriverEnabled2: 1 (registered)'
    } else {
        Write-Log 'AdvIntDriverEnabled2: NOT SET'
    }
    Write-Log 'STATUS_DONE'
    exit 0
}

if ($Mode -eq 'register') {
    # Lifetime registration
    $backupDir = Join-Path $env:LOCALAPPDATA 'IDM_Clean\backup'
    New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    & reg.exe export $dmReg (Join-Path $backupDir "DownloadManager-$stamp.reg") /y 2>&1 | Out-Null
    & reg.exe export $idmReg (Join-Path $backupDir "IDM-HKLM-$stamp.reg") /y 2>&1 | Out-Null
    Write-Log "Registry backups written to $backupDir"

    # Clear ALL existing trial/registration values
    $trialNames = @('FName','LName','Serial','tvfrdt','radxcnt','LstCheck','LastCheckQU','idmvers','Registered')
    foreach ($n in $trialNames) {
        & reg.exe delete $dmReg /v $n /f 2>&1 | Out-Null
    }
    Write-Log "Cleared trial values from $dmReg"

    # Set registration data (matching crack EXE)
    $userName = [System.Environment]::UserName
    & reg.exe add $dmReg /v FName /t REG_SZ /d $userName /f 2>&1 | Out-Null
    & reg.exe add $dmReg /v LName /t REG_SZ /d "" /f 2>&1 | Out-Null
    # NOTE: Serial NOT set - binary patch bypasses serial validation
    # NOTE: idmvers NOT changed - binary patch handles it
    & reg.exe add $dmReg /v Registered /t REG_DWORD /d 1 /f 2>&1 | Out-Null
    Write-Log "Set FName=$userName, LName=(empty), Registered=1 in $dmReg"

    # Mark IDM as registered/activated
    & reg.exe add $idmReg /v AdvIntDriverEnabled2 /t REG_DWORD /d 1 /f 2>&1 | Out-Null
    & reg.exe add $idmReg /v Registered /t REG_DWORD /d 1 /f 2>&1 | Out-Null
    $idmRegNonWow = $idmReg -replace 'Wow6432Node\\', ''
    if ($idmRegNonWow -ne $idmReg) {
        & reg.exe add $idmRegNonWow /v AdvIntDriverEnabled2 /t REG_DWORD /d 1 /f 2>&1 | Out-Null
        & reg.exe add $idmRegNonWow /v Registered /t REG_DWORD /d 1 /f 2>&1 | Out-Null
    }
    Write-Log "Set AdvIntDriverEnabled2=1 (registered) in HKLM"
    Write-Log 'REGISTER_DONE - Binary patch bypasses serial validation.'
    exit 0
}

if ($Mode -eq 'freeze') {
    $backupDir = Join-Path $env:LOCALAPPDATA 'IDM_Clean\backup'
    New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    & reg.exe export $dmReg (Join-Path $backupDir "DownloadManager-$stamp.reg") /y 2>&1 | Out-Null
    & reg.exe export $idmReg (Join-Path $backupDir "IDM-HKLM-$stamp.reg") /y 2>&1 | Out-Null
    Write-Log "Registry backups written to $backupDir"
    $trialNames = @('FName','LName','Serial','tvfrdt','radxcnt','LstCheck','LastCheckQU','idmvers','Registered')
    foreach ($n in $trialNames) {
        & reg.exe delete $dmReg /v $n /f 2>&1 | Out-Null
    }
    Write-Log "Cleared trial values from $dmReg"
    & reg.exe add $idmReg /v AdvIntDriverEnabled2 /t REG_DWORD /d 1 /f 2>&1 | Out-Null
    Write-Log "Set AdvIntDriverEnabled2=1"
    Write-Log 'FREEZE_DONE'
    exit 0
}

# reset mode
foreach ($n in $trialNames) {
    & reg.exe delete $dmReg /v $n /f 2>&1 | Out-Null
}
& reg.exe delete $idmReg /v AdvIntDriverEnabled2 /f 2>&1 | Out-Null
& reg.exe delete $idmReg /v Registered /f 2>&1 | Out-Null
Write-Log 'RESET_DONE'
exit 0