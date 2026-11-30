#!/usr/bin/env powershell
#===============================================================================
# IDM Clean Activate - PowerShell Activation Script v2.1
# Patches IDMan.exe IN MEMORY - same technique as crack EXE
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

# Windows API for memory patching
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
    public static extern bool FlushInstructionCache(IntPtr hProcess, IntPtr lpBaseAddress, uint dwSize);
    
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool CloseHandle(IntPtr hObject);

    public const uint PROCESS_ALL_ACCESS = 0x1F0FFF;
    public const uint CREATE_SUSPENDED = 0x00000004;
    public const uint CREATE_NEW_CONSOLE = 0x00000010;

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

# Patch data - from crack EXE analysis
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

if ($Mode -eq 'patch') {
    if (-not $ExePath -or -not (Test-Path $ExePath)) {
        Write-Log "ERROR: Executable not found: $ExePath"
        exit 1
    }

    Write-Log "Patching IDMan.exe IN MEMORY: $ExePath"

    # Start IDMan.exe in suspended state
    $si = New-Object NativeMethods+STARTUPINFO
    $si.cb = [System.Runtime.InteropServices.Marshal]::SizeOf($si)
    $pi = New-Object NativeMethods+PROCESS_INFORMATION

    try {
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
            Write-Log "ERROR: StartProcess failed (error $err)"
            exit 1
        }
    } catch {
        Write-Log "ERROR: StartProcess exception: $($_.Exception.Message)"
        exit 1
    }

    $hProcess = $pi.hProcess
    $hThread = $pi.hThread
    Write-Log "IDMan.exe started suspended (PID: $($pi.dwProcessId))"

    # Get base address
    try {
        $proc = Get-Process -Id $pid -ErrorAction Stop
    } catch {
        Write-Log "ERROR: Process not found"
        [NativeMethods]::ResumeThread($hThread)
        [NativeMethods]::CloseHandle($hProcess)
        [NativeMethods]::CloseHandle($hThread)
        exit 1
    }

    $mod = $proc.Modules | Where-Object { $_.ModuleName -eq 'IDMan.exe' }
    if (-not $mod) {
        Write-Log "ERROR: IDMan.exe module not found"
        [NativeMethods]::ResumeThread($hThread)
        [NativeMethods]::CloseHandle($hProcess)
        [NativeMethods]::CloseHandle($hThread)
        exit 1
    }

    $baseAddr = $mod.BaseAddress
    Write-Log "Base address: 0x$($baseAddr.ToString('X8'))"

    # Apply patches
    $total = 0
    foreach ($p in $patchOffsets) {
        $addr = [IntPtr]($baseAddr.ToInt64() + $p.off)
        for ($j = 0; $j -lt $p.vals.Count; $j++) {
            $b = [byte]$p.vals[$j]
            $written = 0
            $result = [NativeMethods]::WriteProcessMemory($hProcess, [IntPtr]($absAddr.ToInt64() + $j), [byte[]]$byte, 1, [ref]$written)
            if ($result) { $total++ } else { Write-Log "  WARNING: offset 0x$($p.off.ToString('X8'))+$j failed" }
        }
        Write-Log "  Patched 0x$($p.off.ToString('X8'))"
    }

    # String patch: Trial -> Full
    $searchBytes = [System.Text.Encoding]::ASCII.GetBytes('Trial')
    $replaceBytes = [System.Text.Encoding]::ASCII.GetBytes('Full ')
    $strCount = 0
    $chunkSize = 4096
    $startAddr = $baseAddr.ToInt64()
    $endAddr = $baseAddr.ToInt64() + $mod.ModuleMemorySize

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
                    $b = [byte]$replaceBytes[$k]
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

    Write-Log "Patch complete: $total code bytes + $strCount string patches"
    exit 0
}

# Register mode - close IDM first, then set registry
Get-Process -Name IDMan,IDMBroker -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue

$userName = [System.Environment]::UserName
$trialNames = @('FName','LName','Serial','tvfrdt','radxcnt','LstCheck','LastCheckQU','idmvers','Registered')

foreach ($n in $trialNames) {
    & reg.exe delete $dmReg /v $n /f 2>&1 | Out-Null
}

& reg.exe add $dmReg /v FName /t REG_SZ /d $userName /f 2>&1 | Out-Null
& reg.exe add $dmReg /v LName /t REG_SZ /d "" /f 2>&1 | Out-Null
& reg.exe add $dmReg /v Registered /t REG_DWORD /d 1 /f 2>&1 | Out-Null
& reg.exe add $idmReg /v AdvIntDriverEnabled2 /t REG_DWORD /d 1 /f 2>&1 | Out-Null
& reg.exe add $idmReg /v Registered /t REG_DWORD /d 1 /f 2>&1 | Out-Null

Write-Log "Registration applied: FName=$userName, AdvIntDriverEnabled2=1"
exit 0