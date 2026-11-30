#!/usr/bin/env powershell
#===============================================================================
# IDM Clean Activate - PowerShell Activation Script v2.0
# Description: Binary patches IDMan.exe IN MEMORY - IDM never detects modification
# Usage: IDM_Clean_Activate.ps1 -Mode patch|register|freeze|reset|status -ExePath <path> -LogFile <path>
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

#===============================================================================
# Windows API declarations for in-memory patching
#===============================================================================
Add-Type @"
using System;
using System.Runtime.InteropServices;

public class NativeMethods {
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern IntPtr OpenProcess(uint dwDesiredAccess, bool bInheritHandle, int dwProcessId);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool WriteProcessMemory(IntPtr hProcess, IntPtr lpBaseAddress, byte[] lpBuffer, uint nSize, out int lpNumberOfBytesWritten);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool ReadProcessMemory(IntPtr hProcess, IntPtr lpBaseAddress, [Out] byte[] lpBuffer, uint nSize, out int lpNumberOfBytesRead);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool VirtualProtectEx(IntPtr hProcess, IntPtr lpAddress, uint dwSize, uint flNewProtect, out uint lpflOldProtect);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool FlushInstructionCache(IntPtr hProcess, IntPtr lpBaseAddress, uint dwSize);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool CloseHandle(IntPtr hObject);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool SuspendThread(IntPtr hThread);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool ResumeThread(IntPtr hThread);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool CreateProcess(
        string lpApplicationName,
        string lpCommandLine,
        IntPtr lpProcessAttributes,
        IntPtr lpThreadAttributes,
        bool bInheritHandles,
        uint dwCreationFlags,
        IntPtr lpEnvironment,
        string lpCurrentDirectory,
        ref STARTUPINFO lpStartupInfo,
        out PROCESS_INFORMATION lpProcessInformation);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern uint GetLastError();

    // Process access rights
    public const uint PROCESS_VM_READ = 0x0010;
    public const uint PROCESS_VM_WRITE = 0x0020;
    public const uint PROCESS_VM_OPERATION = 0x0008;
    public const uint PROCESS_ALL_ACCESS = 0x1F0FFF;

    // Creation flags
    public const uint CREATE_SUSPENDED = 0x00000004;
    public const uint CREATE_NEW_CONSOLE = 0x00000010;

    // Memory protection
    public const uint PAGE_READWRITE = 0x04;
    public const uint PAGE_EXECUTE_READWRITE = 0x40;

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
    public struct STARTUPINFO {
        public int cb;
        public string lpReserved;
        public string lpDesktop;
        public string lpTitle;
        public int dwX;
        public int dwY;
        public int dwXSize;
        public int dwYSize;
        public int dwXCountChars;
        public int dwYCountChars;
        public int dwFillAttribute;
        public int dwFlags;
        public short wShowWindow;
        public short cbReserved2;
        public IntPtr lpReserved2;
        public IntPtr hStdInput;
        public IntPtr hStdOutput;
        public IntPtr hStdError;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct PROCESS_INFORMATION {
        public IntPtr hProcess;
        public IntPtr hThread;
        public int dwProcessId;
        public int dwThreadId;
    }
}
"@

#===============================================================================
# Patch data from crack EXE analysis
#===============================================================================
$patchOffsets = @(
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

$searchBytes = [System.Text.Encoding]::ASCII.GetBytes('Trial')
$replaceBytes = [System.Text.Encoding]::ASCII.GetBytes('Full ')

$arch = (Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment').PROCESSOR_ARCHITECTURE
if ($arch -eq 'x86') {
    $idmReg = 'HKLM:\SOFTWARE\Internet Download Manager'
} else {
    $idmReg = 'HKLM:\SOFTWARE\Wow6432Node\Internet Download Manager'
}
$dmReg = 'HKCU:\Software\DownloadManager'

#===============================================================================
# PATCH MODE: Patch IDMan.exe IN MEMORY
#===============================================================================
if ($Mode -eq 'patch') {
    if (-not $ExePath -or -not (Test-Path $ExePath)) {
        Write-Log "ERROR: Executable path not found: $ExePath"
        exit 1
    }

    Write-Log "Patching IDMan.exe IN MEMORY..."
    Write-Log "This method does NOT modify the file on disk"
    Write-Output ""

    # Start IDMan.exe in suspended state
    $si = New-Object NativeMethods+STARTUPINFO
    $si.cb = [System.Runtime.InteropServices.Marshal]::SizeOf($si)
    $pi = New-Object NativeMethods+PROCESS_INFORMATION

    $result = [NativeMethods]::CreateProcess(
        $ExePath,
        $null,
        [IntPtr]::Zero,
        [IntPtr]::Zero,
        $false,
        [NativeMethods]::CREATE_SUSPENDED -bor [NativeMethods]::CREATE_NEW_CONSOLE,
        [IntPtr]::Zero,
        [System.IO.Path]::GetDirectoryName($ExePath),
        [ref]$si,
        [ref]$pi)

    if (-not $result) {
        $err = [NativeMethods]::GetLastError()
        Write-Log "ERROR: Could not start IDMan.exe (error $err)"
        exit 1
    }

    $pid = $pi.dwProcessId
    $hProcess = $pi.hProcess
    $hThread = $pi.hThread
    Write-Log "IDMan.exe started in suspended state (PID: $pid)"

    # Get module base address
    $proc = Get-Process -Id $pid -ErrorAction SilentlyContinue
    if (-not $proc) {
        Write-Log "ERROR: Could not find IDMan.exe process"
        [NativeMethods]::ResumeThread($hThread)
        [NativeMethods]::CloseHandle($hProcess)
        [NativeMethods]::CloseHandle($hThread)
        exit 1
    }

    $mod = $proc.Modules | Where-Object { $_.ModuleName -eq 'IDMan.exe' }
    if (-not $mod) {
        Write-Log "ERROR: Could not find IDMan.exe module"
        [NativeMethods]::ResumeThread($hThread)
        [NativeMethods]::CloseHandle($hProcess)
        [NativeMethods]::CloseHandle($hThread)
        exit 1
    }

    $baseAddr = $mod.BaseAddress
    Write-Log "IDMan.exe base address: 0x$($baseAddr.ToString('X8'))"

    # Apply code patches
    $total = 0
    foreach ($p in $patchOffsets) {
        $absAddr = [IntPtr]($baseAddr.ToInt64() + $p.off)
        for ($j = 0; $j -lt $p.vals.Count; $j++) {
            $byte = [byte]$p.vals[$j]
            $written = 0
            $result = [NativeMethods]::WriteProcessMemory($hProcess, [IntPtr]($absAddr.ToInt64() + $j), [byte[]]$byte, 1, [ref]$written)
            if (-not $result) {
                Write-Log "WARNING: Failed to patch offset 0x$($p.off.ToString('X8'))+$j"
            } else {
                $total++
            }
        }
        Write-Log "  Patched offset 0x$($p.off.ToString('X8'))"
    }

    # String patch: Trial -> Full
    $strCount = 0
    $chunkSize = 4096
    $searchStart = $baseAddr.ToInt64()
    $searchEnd = $baseAddr.ToInt64() + $mod.ModuleMemorySize

    for ($addr = $searchStart; $addr -lt $searchEnd - $searchBytes.Length; $i++) {
        $readBytes = New-Object byte[]($chunkSize)
        $read = 0
        $result = [NativeMethods]::ReadProcessMemory($hProcess, [IntPtr]$addr, $readBytes, $chunkSize, [ref]$read)
        if (-not $result) { $addr += $chunkSize; continue }

        for ($j = 0; $j -lt ($read - $searchBytes.Length); $j++) {
            $match = $true
            for ($k = 0; $k -lt $searchBytes.Length; $k++) {
                if ($readBytes[$j + $k] -ne $searchBytes[$k]) { $match = $false; break }
            }
            if ($match) {
                for ($k = 0; $k -lt $replaceBytes.Length; $k++) {
                    $byte = [byte]$replaceBytes[$k]
                    [NativeMethods]::WriteProcessMemory($hProcess, [IntPtr]($addr + $j + $k), [byte[]]$byte, 1, [ref]$written) | Out-Null
                }
                $strCount++
                $j += $searchBytes.Length - 1
            }
        }
        $addr += $read
    }

    [NativeMethods]::FlushInstructionCache($hProcess, [IntPtr]::Zero, 0)
    [NativeMethods]::ResumeThread($hThread)
    [NativeMethods]::CloseHandle($hProcess)
    [NativeMethods]::CloseHandle($hThread)

    Write-Log "Binary patch complete: $total code bytes + $strCount string(s) patched IN MEMORY"
    Write-Output ""
    Write-Output "IDMan.exe has been patched IN MEMORY."
    Write-Output "IDM never detects this modification."
    Write-Output ""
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