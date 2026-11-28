param(
    [Parameter(Mandatory=$true)]
    [ValidateSet('freeze','reset','status')]
    [string]$Mode,
    [string]$LogFile
)

$ErrorActionPreference = 'SilentlyContinue'

function Write-Log {
    param([string]$Message)
    $line = '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    Write-Output $line
    if ($LogFile) {
        try { Add-Content -Path $LogFile -Value $line -Encoding ASCII -ErrorAction SilentlyContinue } catch { }
    }
}

# Enable the privileges needed to take ownership of locked registry keys.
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

# IDM is 32-bit, so on 64-bit Windows its trial keys live under WOW6432Node.
$arch = (Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment').PROCESSOR_ARCHITECTURE
if ($arch -eq 'x86') {
    $clsidRel = 'Software\Classes\CLSID'
    $idmReg   = 'HKLM\SOFTWARE\Internet Download Manager'
} else {
    $clsidRel = 'Software\Classes\WOW6432Node\CLSID'
    $idmReg   = 'HKLM\SOFTWARE\Wow6432Node\Internet Download Manager'
}

Write-Log "Mode=$Mode  CLSID=$clsidRel"

$parent = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($clsidRel)
if ($null -eq $parent) {
    Write-Log "ERROR: cannot open parent CLSID key"
    exit 1
}
$guidNames = @($parent.GetSubKeyNames() | Where-Object {
    $_ -match '^\{[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}\}$'
})
$parent.Close()
Write-Log "GUID keys found: $($guidNames.Count)"

# Find keys that look like IDM trial-state keys. A key that is already locked
# is included too, so repeated freezes and resets stay idempotent.
$candidates = @()
foreach ($name in $guidNames) {
    $path = "$clsidRel\$name"
    $key = $null
    try {
        $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($path)
        if ($null -eq $key) {
            $candidates += $name
            Write-Log "  ${name}: locked/unreadable -> included"
            continue
        }
        $reasons = @()
        $valueNames = @($key.GetValueNames())
        $subNames   = @($key.GetSubKeyNames())

        foreach ($vn in $valueNames) {
            if ($vn -match 'MData|Model|scansk|Therad') { $reasons += 'marker'; break }
        }
        if ($subNames -contains 'Version') {
            $vsub = $key.OpenSubKey('Version')
            if ($null -ne $vsub) {
                $dv = [string]$vsub.GetValue('')
                if ($dv -match '^\d+$' -and $subNames.Count -eq 1) { $reasons += 'version' }
                $vsub.Close()
            }
        }
        $def = [string]$key.GetValue('')
        if ($subNames.Count -eq 0 -and $valueNames.Count -eq 0) {
            $reasons += 'empty'
        } elseif ($subNames.Count -eq 0 -and ($def -match '^\d+$' -or $def -match '[\+=]')) {
            $reasons += 'default'
        }
        $key.Close()
        if ($reasons.Count -gt 0) {
            $candidates += $name
            Write-Log "  ${name}: $($reasons -join ',') -> included"
        }
    } catch {
        if ($null -ne $key) { try { $key.Close() } catch { } }
        $candidates += $name
        Write-Log "  ${name}: unreadable -> included"
    }
}
Write-Log "Candidate keys: $($candidates.Count)"

function Unlock-Key {
    param([string]$Path)
    $admins = New-Object System.Security.Principal.SecurityIdentifier('S-1-5-32-544')
    $rsw = [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree
    $to  = [System.Security.AccessControl.RegistryRights]::TakeOwnership
    $cp  = [System.Security.AccessControl.RegistryRights]::ChangePermissions

    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($Path, $rsw, $to)
    if ($null -eq $key) { throw "cannot take ownership: $Path" }
    $acl = New-Object System.Security.AccessControl.RegistrySecurity
    $acl.SetOwner($admins)
    $key.SetAccessControl($acl)

    $key2 = $key.OpenSubKey('', $rsw, $cp)
    if ($null -eq $key2) { $key.Close(); throw "cannot change permissions: $Path" }
    $acl2 = New-Object System.Security.AccessControl.RegistrySecurity
    $rule = New-Object System.Security.AccessControl.RegistryAccessRule($admins,'FullControl','ContainerInherit','None','Allow')
    $acl2.ResetAccessRule($rule)
    $key2.SetAccessControl($acl2)
    $key2.Close()
    $key.Close()
}

function Lock-Key {
    param([string]$Path)
    $nobody   = New-Object System.Security.Principal.SecurityIdentifier('S-1-0-0')
    $everyone = New-Object System.Security.Principal.SecurityIdentifier('S-1-1-0')
    $rsw = [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree
    $to  = [System.Security.AccessControl.RegistryRights]::TakeOwnership
    $cp  = [System.Security.AccessControl.RegistryRights]::ChangePermissions

    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($Path, $rsw, $to)
    if ($null -eq $key) { throw "cannot take ownership: $Path" }
    $acl = New-Object System.Security.AccessControl.RegistrySecurity
    $acl.SetOwner($nobody)
    $key.SetAccessControl($acl)

    $key2 = $key.OpenSubKey('', $rsw, $cp)
    if ($null -eq $key2) { $key.Close(); throw "cannot change permissions: $Path" }
    $acl2 = New-Object System.Security.AccessControl.RegistrySecurity
    $rule = New-Object System.Security.AccessControl.RegistryAccessRule($everyone,'FullControl','ContainerInherit','None','Deny')
    $acl2.ResetAccessRule($rule)
    $key2.SetAccessControl($acl2)
    $key2.Close()
    $key.Close()
}

$trialNames = @('FName','LName','Serial','tvfrdt','radxcnt','LstCheck','LastCheckQU')
$dmReg = 'HKCU\Software\DownloadManager'

if ($Mode -eq 'status') {
    Write-Log '===== STATUS ====='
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
        Write-Log 'AdvIntDriverEnabled2: 1'
    } else {
        Write-Log 'AdvIntDriverEnabled2: NOT SET'
    }

    $present = @()
    foreach ($n in $trialNames) {
        $null = & reg.exe query $dmReg /v $n 2>&1
        if ($LASTEXITCODE -eq 0) { $present += $n }
    }
    if ($present.Count -eq 0) {
        Write-Log 'Trial timestamp values in HKCU: NONE'
    } else {
        Write-Log "Trial timestamp values in HKCU: $($present -join ', ') (IDM recreates these at startup; the CLSID locks are the freeze)"
    }

    $locked = 0
    foreach ($name in $candidates) {
        $path = "$clsidRel\$name"
        $k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($path)
        if ($null -eq $k) {
            $locked++
            Write-Log "  $name : LOCKED"
        } else {
            Write-Log "  $name : WRITABLE"
            $k.Close()
        }
    }
    Write-Log "Locked CLSID keys: $locked of $($candidates.Count)"
    if ($candidates.Count -gt 0 -and $locked -eq $candidates.Count) {
        Write-Log 'RESULT: FROZEN'
    } else {
        Write-Log 'RESULT: NOT FROZEN'
    }
    Write-Log 'STATUS_DONE'
    exit 0
}

# Close IDM so it cannot rewrite trial state while we work.
Get-Process -Name IDMan,IDMBroker -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue

if ($Mode -eq 'freeze') {
    $backupDir = Join-Path $env:LOCALAPPDATA 'IDM_Clean\backup'
    New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'

    & reg.exe export $dmReg (Join-Path $backupDir "DownloadManager-$stamp.reg") /y 2>&1 | Out-Null
    & reg.exe export $idmReg (Join-Path $backupDir "IDM-HKLM-$stamp.reg") /y 2>&1 | Out-Null
    Write-Log "Registry backups written to $backupDir"

    foreach ($n in $trialNames) {
        & reg.exe delete $dmReg /v $n /f 2>&1 | Out-Null
    }
    Write-Log "Removed trial values from $dmReg"

    & reg.exe add $idmReg /v AdvIntDriverEnabled2 /t REG_DWORD /d 1 /f 2>&1 | Out-Null
    Write-Log "Set AdvIntDriverEnabled2=1"

    foreach ($name in $candidates) {
        $path = "$clsidRel\$name"
        try {
            Unlock-Key $path
            & reg.exe export "HKCU\$clsidRel\$name" (Join-Path $backupDir "CLSID-$name-$stamp.reg") /y 2>&1 | Out-Null
            Lock-Key $path
            try {
                Remove-Item -Path "HKCU:\$clsidRel\$name" -Recurse -Force -ErrorAction Stop | Out-Null
                Write-Log "  $name : removed"
            } catch {
                Write-Log "  $name : locked"
            }
        } catch {
            Write-Log "  $name : ERROR $($_.Exception.Message)"
        }
    }
    Write-Log 'FREEZE_DONE'
    exit 0
}

# reset mode: unlock the trial keys, clear the helper flag and trial values
foreach ($name in $candidates) {
    $path = "$clsidRel\$name"
    try {
        Unlock-Key $path
        Write-Log "  $name : unlocked"
    } catch {
        Write-Log "  $name : ERROR $($_.Exception.Message)"
    }
}
& reg.exe delete $idmReg /v AdvIntDriverEnabled2 /f 2>&1 | Out-Null
foreach ($n in $trialNames) {
    & reg.exe delete $dmReg /v $n /f 2>&1 | Out-Null
}
Write-Log 'RESET_DONE'
exit 0
