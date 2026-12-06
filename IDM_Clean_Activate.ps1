<#
    IDM Clean Activate v3.14.0
    ---------------------------------------------------------------------------
    Registers Internet Download Manager for life using ONLY the documented
    binary patch set + registry values. No third-party crack executable.

    Patch sites are found by byte signature, not fixed offsets, so any 6.43
    build whose code layout matches is supported (19.x, 20.x, and later).
    If a signature does not match, nothing is written.

    Modes:
      activate  (default)  Install/update IDM if needed, patch, register, verify.
      preview              Show exactly what activate would do; write nothing.
      status               Show current state (no admin needed).
      restore              Restore the original IDMan.exe and registry values.
      selftest             Prove the patch engine reproduces known-good files.
      diag                 Print a full diagnostic report.
      watch                Watch IDMan.exe for changes (diagnostic).
      help                 Show usage.

    Safety:
      * Never writes an unrecognised binary.
      * Verifies the official installer's Tonec Authenticode signature.
      * Pins the fallback installer by SHA-256.
      * Writes IDMan.exe through a temporary file and an atomic replace.
      * Saves the original registry values before changing them.
      * Restores the pristine backup automatically if the live licence check fails.
#>
[CmdletBinding()]
param(
    [ValidateSet('activate', 'preview', 'status', 'restore', 'selftest', 'diag', 'watch', 'help')]
    [string]$Mode = 'activate',
    [switch]$Elevated,
    [switch]$Force,
    [switch]$Preview,
    [switch]$WhatIf,
    [switch]$NoUpdate,
    [switch]$NoNetwork,
    [string]$IdmPath,
    [ValidateRange(1, 3600)]
    [int]$Seconds = 120
)

$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
}
catch { }

# Strict mode catches typos and uninitialised variables. Every function below
# is written for it; remove only if a PowerShell host cannot handle it.
Set-StrictMode -Version 2.0

$script:Version = '3.14.0'
$script:Invariant = [Globalization.CultureInfo]::InvariantCulture
$script:PreviewOnly = [bool]($Preview -or $WhatIf -or ($Mode -eq 'preview'))
$script:NoNetwork = [bool]$NoNetwork
$script:NoUpdate = [bool]($NoUpdate -or $NoNetwork)
$script:UserAgent = 'IDM-Clean-Activate/' + $script:Version
$script:PowerShellExe = $null

if ($script:PreviewOnly -and $Mode -eq 'activate') { $Mode = 'preview' }

# --------------------------------------------------------------------------
# Logging
# --------------------------------------------------------------------------
$WorkDir = Join-Path $env:LOCALAPPDATA 'IDM_Clean'
try {
    if (-not (Test-Path -LiteralPath $WorkDir)) {
        New-Item -ItemType Directory -Path $WorkDir -Force -ErrorAction Stop | Out-Null
    }
}
catch {
    $WorkDir = Join-Path $env:TEMP 'IDM_Clean'
    New-Item -ItemType Directory -Path $WorkDir -Force -ErrorAction SilentlyContinue | Out-Null
}

$LogFile = Join-Path $WorkDir 'activate.log'
$script:RegBackupFile = Join-Path $WorkDir 'registry-backup.json'

function Rotate-Log {
    try {
        if ((Test-Path -LiteralPath $LogFile) -and ((Get-Item -LiteralPath $LogFile).Length -gt 1MB)) {
            Move-Item -LiteralPath $LogFile -Destination ($LogFile + '.1') -Force -ErrorAction SilentlyContinue
        }
    }
    catch { }
}

function Say {
    param([string]$Text = '', [string]$Color = 'Gray')
    Write-Host $Text -ForegroundColor $Color
    try { Add-Content -LiteralPath $LogFile -Value $Text -Encoding UTF8 -ErrorAction SilentlyContinue } catch { }
}

function Say-LogOnly {
    param([string]$Text = '')
    try { Add-Content -LiteralPath $LogFile -Value $Text -Encoding UTF8 -ErrorAction SilentlyContinue } catch { }
}

function Write-LogHeader {
    Say-LogOnly ''
    Say-LogOnly ('=' * 60)
    Say-LogOnly ('  IDM Clean Activate v' + $script:Version)
    Say-LogOnly ('  ' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss', $script:Invariant))
    Say-LogOnly ('  mode=' + $Mode + ' preview=' + $script:PreviewOnly + ' noUpdate=' + $script:NoUpdate + ' noNetwork=' + $script:NoNetwork)
    Say-LogOnly ('  OS=' + [Environment]::OSVersion.VersionString + '  PS=' + $PSVersionTable.PSVersion.ToString())
    Say-LogOnly ('  admin=' + (Test-Admin) + ' 64bitProcess=' + [Environment]::Is64BitProcess)
    Say-LogOnly ('=' * 60)
}

function Fail {
    param([string]$Text)
    Say ''
    Say ('  [FAILED] ' + $Text) 'Red'
    Say ('  Log: ' + $LogFile) 'DarkGray'
}

# --------------------------------------------------------------------------
# Constants
# --------------------------------------------------------------------------
$script:IDMDir = $null
$script:IDMExe = $null
$script:IDMBak = $null
$script:IdmCandidates = @()

$script:HkcuIdm = 'HKCU:\Software\DownloadManager'
# A 32-bit PowerShell process sees HKLM\SOFTWARE redirected to Wow6432Node,
# so use the redirected path only from a 64-bit process.
$script:HklmIdm = if ([Environment]::Is64BitProcess) {
    'HKLM:\SOFTWARE\Wow6432Node\Internet Download Manager'
}
else {
    'HKLM:\SOFTWARE\Internet Download Manager'
}

# Files IDM needs for browser/system integration. Missing files make IDM show
# "IDM cannot find N file(s) ... Please reinstall IDM" at startup, but they do
# not affect the licence state. Checked and warned about, never a hard failure.
$script:IntegrationFiles = @('IDMShellExt64.dll', 'IDMMsgHost.exe', 'Uninstall.exe')

# The patch engine finds every site by byte signature instead of a fixed file
# offset. That is what makes it work across 6.43 builds. If a signature is not
# found the engine refuses to write, so an unknown build cannot be corrupted.
#
# Each signature is a sequence of hex bytes; "??" matches any byte. Offsets are
# relative to the start of the match. Count is the number of matches the
# signature must have - a different count means "not this build" and aborts.
$script:PatchSignatures = @(
    @{ Name = 'nag dialog 1'; Pattern = '?? FF 68 ?? ?? ?? ?? 64 A1 00 00 00 00 50 81 EC 64 01 00 00 A1 ?? ?? ?? ?? 33 C4 89 84 24 60 01 00 00 53 56 A1'; Count = 1; Offsets = @(0); Orig = @(0x6A); New = @(0xC3) },
    @{ Name = 'nag dialog 2'; Pattern = '?? FF 68 ?? ?? ?? ?? 64 A1 00 00 00 00 50 83 EC 64 A1 ?? ?? ?? ?? 33 C4 89 44 24 60 53 56 A1'; Count = 1; Offsets = @(0); Orig = @(0x6A); New = @(0xC3) },
    @{ Name = 'nag dialog 3'; Pattern = '?? FF 68 ?? ?? ?? ?? 64 A1 00 00 00 00 50 81 EC 64 01 00 00 A1 ?? ?? ?? ?? 33 C4 89 84 24 60 01 00 00 53 56 57 A1'; Count = 1; Offsets = @(0); Orig = @(0x6A); New = @(0xC3) },
    @{ Name = 'nag dialog 4'; Pattern = '?? FF 68 ?? ?? ?? ?? 64 A1 00 00 00 00 50 81 EC C4 01 00 00 A1 ?? ?? ?? ?? 33 C4 89 84 24 C0 01 00 00 53 55 56 57 A1'; Count = 2; Offsets = @(0); Orig = @(0x6A); New = @(0xC3) },
    @{ Name = 'nag dialog 5'; Pattern = '?? 8B EC 83 E4 F8 6A FF 68 ?? ?? ?? ?? 64 A1 00 00 00 00 50 81 EC CC 01 00 00 A1 ?? ?? ?? ?? 33 C4 89 84 24 C4 01 00 00 56 57 A1'; Count = 1; Offsets = @(0); Orig = @(0x55); New = @(0xC3) },
    @{ Name = 'nag dialog 6'; Pattern = '?? FF 68 ?? ?? ?? ?? 64 A1 00 00 00 00 50 83 EC 2C A1 ?? ?? ?? ?? 33 C4 89 44 24 28 53 56 57 A1'; Count = 1; Offsets = @(0); Orig = @(0x6A); New = @(0xC3) },

    # Trial-state test: `test eax,eax / jnz` -> `xor eax,eax / jnz` (never taken).
    @{ Name = 'trial state'; Pattern = '?? C0 0F 85 ?? ?? ?? ?? C6 85 4F F5 FF FF 01'; Count = 1; Offsets = @(0); Orig = @(0x85); New = @(0x33) },

    # Licence counter: `and eax,0xF / add eax,0xF` -> `mov eax,0x7FFFFFFF / nop`.
    @{ Name = 'licence counter'; Pattern = '83 E0 0F 83 C0 0F A3'; PatchedPattern = 'B8 FF FF FF 7F 90 A3'; Count = 1; Offsets = @(0,1,2,3,4,5); Orig = @(0x83,0xE0,0x0F,0x83,0xC0,0x0F); New = @(0xB8,0xFF,0xFF,0xFF,0x7F,0x90) },

    # Two copies of a registration check: `je +0x2A` -> `jmp +0x2A`.
    @{ Name = 'registration check'; Pattern = '84 C0 ?? 2A 80 7C 24 07 00 75 23'; Count = 2; Offsets = @(2); Orig = @(0x74); New = @(0xEB) },

    # Trial-expired branch: `jnz rel32` -> `nop / jmp rel32` (always taken).
    @{ Name = 'trial branch'; Pattern = '2B C2 83 F8 02 ?? ?? ?? ?? ?? ?? E8 ?? ?? ?? ?? 85 C0 0F 85 ?? ?? ?? ?? 8D 8D C4 FE 01 00'; Count = 1; Offsets = @(5,6); Orig = @(0x0F,0x85); New = @(0x90,0xE9) },

    # Download nag: `cmp [..],0 / je +0x0D` -> `jmp +0x0D`.
    @{ Name = 'download nag'; Pattern = '83 3D ?? ?? ?? ?? 00 ?? 0D E8 ?? ?? ?? ?? 85 C0 0F 84'; Count = 1; Offsets = @(7); Orig = @(0x74); New = @(0xEB) },

    # Trial counter pair (current, maximum) in .data: 1/30 -> 0/INT_MAX.
    @{ Name = 'trial counter'; Pattern = '01 00 00 00 1E 00 00 00'; PatchedPattern = '00 00 00 00 FF FF FF 7F'; Count = 1; Offsets = @(0,4,5,6,7); Orig = @(0x01,0x1E,0x00,0x00,0x00); New = @(0x00,0xFF,0xFF,0xFF,0x7F) }
)

# Base plan size: 2 checksum bytes + 4 certificate bytes that are non-zero on
# current builds + every signature byte. Extra certificate bytes are added
# dynamically if a future build has them non-zero.
$script:BaseSiteCount = 2 + 4 +
    (($script:PatchSignatures | ForEach-Object { $_.Offsets.Count * $_.Count } | Measure-Object -Sum).Sum)

# IDM has no documented switch to disable its update check. LstCheck is pushed
# forward as a best-effort hint only and is never counted as a success criterion.
$script:FarFutureDate = '12/31/99'

# Known-good references. Input hash -> expected patched hash. Used by selftest
# and to prove the engine produced exactly the known-good registered binary.
$script:KnownGood = @{
    'CD14784A3B8AD439E423083229709CC0881C0B794A8AB6F49C357639336BD1F5' = [pscustomobject]@{
        Label   = '6.43.19.2'
        Patched = 'BF64852A895952625560D29DFADC77BAFF183DFEEF0AD8FBAA054DFCD8992C07'
    }
    '8C7DD0642C2B8D5F3E12E762B718842ED54D26AE1567AD60A02C1B4FE7E8E099' = [pscustomobject]@{
        Label   = '6.43.20.2'
        Patched = '7DC3C3428956E33606548468D485B3663BCB732F2AED30B46529DB2FEF88631C'
    }
}
$script:KnownPatched = @{
    'BF64852A895952625560D29DFADC77BAFF183DFEEF0AD8FBAA054DFCD8992C07' = '6.43.19.2'
    '7DC3C3428956E33606548468D485B3663BCB732F2AED30B46529DB2FEF88631C' = '6.43.20.2'
}

# Pinned fallback installers, tried in order. The first entry is Tonec's
# current official build20 (SHA-256 + Tonec signature verified). The archived
# build19 copies are a second line of defence; Tonec's old build19 URL now
# serves build20, so it is deliberately not used here.
$script:FallbackPackages = @(
    [pscustomobject]@{
        Label      = '6.43 build 20 (official)'
        Url        = 'https://download.internetdownloadmanager.com/idman643build20.exe'
        Sha256     = '7AE9A65A10D26633EDA1A4215EF11CB5DCEFDCA6AF6B6AC5CD99831EDD34E3BD'
        MinVersion = '6, 43, 20'
    }
    [pscustomobject]@{
        Label      = '6.43 build 19 (archive)'
        Url        = 'https://web.archive.org/web/20261130233127id_/https://download.internetdownloadmanager.com/idman643build19.exe'
        Sha256     = 'AB577063D4D157CACF126D38DB237886493E5888A3E1E259DFB72E95B297376B'
        MinVersion = '6, 43, 19'
    }
    [pscustomobject]@{
        Label      = '6.43 build 19 (archive 2)'
        Url        = 'https://web.archive.org/web/20261128162517id_/https://download.internetdownloadmanager.com/idman643build19.exe'
        Sha256     = 'AB577063D4D157CACF126D38DB237886493E5888A3E1E259DFB72E95B297376B'
        MinVersion = '6, 43, 19'
    }
)

# The official download page names the current installer (for example
# idman643build20.exe). It is read at run time so the activator can offer a
# real update instead of assuming a build.
$script:DownloadPage = 'https://www.internetdownloadmanager.com/download.html'
$script:DownloadBase = 'https://download.internetdownloadmanager.com/'

# Registry values written during activation. Kept in one place so preview,
# backup and restore always agree.
$script:RegTargets = @(
    [pscustomobject]@{ Path = $script:HkcuIdm; Name = 'FName'; Kind = 'String' }
    [pscustomobject]@{ Path = $script:HkcuIdm; Name = 'LName'; Kind = 'String' }
    [pscustomobject]@{ Path = $script:HkcuIdm; Name = 'Registered'; Kind = 'DWord' }
    [pscustomobject]@{ Path = $script:HkcuIdm; Name = 'idmvers'; Kind = 'String' }
    [pscustomobject]@{ Path = $script:HkcuIdm; Name = 'Serial'; Kind = 'String' }
    [pscustomobject]@{ Path = $script:HkcuIdm; Name = 'LstCheck'; Kind = 'String' }
    [pscustomobject]@{ Path = $script:HklmIdm; Name = 'AdvIntDriverEnabled2'; Kind = 'DWord' }
)

# --------------------------------------------------------------------------
# Basic helpers
# --------------------------------------------------------------------------
function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-Sha256 {
    param([byte[]]$Bytes)
    if ($null -eq $Bytes) { return $null }
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash($Bytes))).Replace('-', '') }
    finally { $sha.Dispose() }
}

function Mask-Name {
    param([string]$Name)
    if ([string]::IsNullOrEmpty($Name)) { return '<not set>' }
    if ($Name.Length -le 2) { return ('*' * $Name.Length) }
    return ($Name.Substring(0, 1) + ('*' * ($Name.Length - 2)) + $Name.Substring($Name.Length - 1))
}

function Get-IdmVersion {
    param([string]$Path)
    try { return (Get-Item -LiteralPath $Path).VersionInfo.FileVersion }
    catch { return $null }
}

# "6, 43, 20, 2" -> @(6,43,20,2). Returns $null for an unparseable string.
function Get-VersionParts {
    param([string]$VersionString)
    if (-not $VersionString) { return $null }
    $m = [regex]::Match($VersionString, '^\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)(?:\s*,\s*(\d+))?')
    if (-not $m.Success) { return $null }
    $parts = @([int]$m.Groups[1].Value, [int]$m.Groups[2].Value, [int]$m.Groups[3].Value)
    if ($m.Groups[4].Success) { $parts += [int]$m.Groups[4].Value }
    return $parts
}

function Format-Version {
    param([string]$VersionString)
    $p = Get-VersionParts $VersionString
    if (-not $p) { return $VersionString }
    return ($p -join '.')
}

function Format-BuildLabel {
    param([string]$VersionString)
    $p = Get-VersionParts $VersionString
    if (-not $p) { return $VersionString }
    if ($p.Count -ge 4 -and $p[3] -ne 0) { return ($p -join '.') }
    return ('{0}.{1} build {2}' -f $p[0], $p[1], $p[2])
}

# True only when $Installed is strictly older than $Latest. Missing components
# count as zero, so 20.2 is not older than 20 and 19.3 is older than 20.
function Test-VersionOlder {
    param([string]$Installed, [string]$Latest)
    $a = Get-VersionParts $Installed
    $b = Get-VersionParts $Latest
    if (-not $a -or -not $b) { return $false }
    $n = [Math]::Max($a.Count, $b.Count)
    for ($i = 0; $i -lt $n; $i++) {
        $x = if ($i -lt $a.Count) { $a[$i] } else { 0 }
        $y = if ($i -lt $b.Count) { $b[$i] } else { 0 }
        if ($x -lt $y) { return $true }
        if ($x -gt $y) { return $false }
    }
    return $false
}

function Get-InvariantDate {
    return (Get-Date).ToString('MM/dd/yy', $script:Invariant)
}

# --------------------------------------------------------------------------
# PE helpers
# --------------------------------------------------------------------------
function Get-PeInfo {
    param([byte[]]$Bytes)
    $info = [pscustomobject]@{
        Ok         = $false
        Reason     = ''
        PeOff      = 0
        OptOff     = 0
        OptSize    = 0
        Magic      = 0
        Sections   = 0
        End        = 0
        Checksum   = 0
        CertEntry  = 0
        CertBytes  = 0
    }
    if ($null -eq $Bytes -or $Bytes.Length -lt 0x100) {
        $info.Reason = 'file is too small to be a PE image'
        return $info
    }
    if ($Bytes[0] -ne 0x4D -or $Bytes[1] -ne 0x5A) {
        $info.Reason = 'missing MZ header'
        return $info
    }
    try {
        $peOff = [BitConverter]::ToInt32($Bytes, 0x3C)
        $info.PeOff = $peOff
        if ($peOff -lt 0x40 -or ($peOff + 0x18) -gt $Bytes.Length) {
            $info.Reason = 'invalid PE header offset'
            return $info
        }
        if ($Bytes[$peOff] -ne 0x50 -or $Bytes[$peOff + 1] -ne 0x45 -or
            $Bytes[$peOff + 2] -ne 0 -or $Bytes[$peOff + 3] -ne 0) {
            $info.Reason = 'missing PE signature'
            return $info
        }
        $numSec = [BitConverter]::ToUInt16($Bytes, $peOff + 6)
        $optSize = [BitConverter]::ToUInt16($Bytes, $peOff + 20)
        $info.Sections = $numSec
        $info.OptSize = $optSize
        if ($numSec -lt 1 -or $numSec -gt 96) {
            $info.Reason = 'invalid section count'
            return $info
        }
        $opt = $peOff + 24
        $info.OptOff = $opt
        if ($optSize -lt 0x44 -or ($opt + $optSize) -gt $Bytes.Length) {
            $info.Reason = 'invalid optional header size'
            return $info
        }
        $magic = [BitConverter]::ToUInt16($Bytes, $opt)
        $info.Magic = $magic
        if ($magic -ne 0x10B -and $magic -ne 0x20B) {
            $info.Reason = 'unsupported PE optional-header magic'
            return $info
        }
        $secOff = $opt + $optSize
        if (($secOff + ($numSec * 40)) -gt $Bytes.Length) {
            $info.Reason = 'section table is outside the file'
            return $info
        }
        $end = 0
        for ($i = 0; $i -lt $numSec; $i++) {
            $o = $secOff + ($i * 40)
            $rawSize = [int64][BitConverter]::ToUInt32($Bytes, $o + 16)
            $rawPtr = [int64][BitConverter]::ToUInt32($Bytes, $o + 20)
            $e = $rawPtr + $rawSize
            if ($e -gt $Bytes.Length) {
                $info.Reason = 'section data is outside the file'
                return $info
            }
            if ($e -gt $end) { $end = $e }
        }
        $info.End = [int]$end
        $info.Checksum = $opt + 0x40
        if (($info.Checksum + 4) -gt $Bytes.Length) {
            $info.Reason = 'checksum field is outside the file'
            return $info
        }
        $ddOff = if ($magic -eq 0x20B) { $opt + 0x70 } else { $opt + 0x60 }
        $numDirsOff = if ($magic -eq 0x20B) { $opt + 0x6C } else { $opt + 0x5C }
        if (($numDirsOff + 4) -le ($opt + $optSize)) {
            $numDirs = [BitConverter]::ToUInt32($Bytes, $numDirsOff)
            if ($numDirs -gt 4 -and (($ddOff + (5 * 8)) -le ($opt + $optSize))) {
                $info.CertEntry = $ddOff + (4 * 8)
                $info.CertBytes = 8
            }
        }
        $info.Ok = $true
        return $info
    }
    catch {
        $info.Reason = 'could not parse the PE header: ' + $_.Exception.Message
        return $info
    }
}

function Get-EndOfSections {
    param([byte[]]$Bytes)
    $pe = Get-PeInfo $Bytes
    if ($pe.Ok) { return $pe.End }
    return 0
}

function Get-ChecksumOffset {
    param([byte[]]$Bytes)
    $pe = Get-PeInfo $Bytes
    if ($pe.Ok) { return $pe.Checksum }
    return 0
}

# --------------------------------------------------------------------------
# Patch engine
# --------------------------------------------------------------------------
$script:PatternCache = @{}
$script:PlanCache = @{}

function Find-PatternOffsets {
    param([string]$Text, [string]$Pattern)
    if (-not $script:PatternCache.ContainsKey($Pattern)) {
        $sb = New-Object System.Text.StringBuilder
        foreach ($tok in $Pattern.Split(' ')) {
            if ($tok -eq '??') { [void]$sb.Append('[\s\S]') }
            else { [void]$sb.Append('\x' + $tok) }
        }
        $rx = New-Object System.Text.RegularExpressions.Regex(
            $sb.ToString(),
            [System.Text.RegularExpressions.RegexOptions]::Singleline)
        $script:PatternCache[$Pattern] = $rx
    }
    $regex = $script:PatternCache[$Pattern]
    $hits = New-Object System.Collections.ArrayList
    foreach ($m in $regex.Matches($Text)) { [void]$hits.Add($m.Index) }
    return @($hits)
}

function Test-PatchByte {
    param($Patch, [byte]$Value)
    if ($Value -eq $Patch.Orig -or $Value -eq $Patch.New) { return $true }
    $alt = $Patch['Alt']
    if ($alt -and ($alt -contains $Value)) { return $true }
    return $false
}

# Discovers every patch site in $Bytes. Returns:
#   Entries - the byte patches (Off/Orig/New/Site)
#   Missing - signatures that did not match exactly (build not recognised)
#   Bad     - sites whose current byte is neither original nor patched
#   Total   - number of byte patches
# Nothing is written here; callers refuse to patch unless Missing and Bad are
# both empty.
function Get-PatchPlan {
    param([byte[]]$Bytes)

    $plan = New-Object System.Collections.ArrayList
    $missing = New-Object System.Collections.ArrayList
    $bad = New-Object System.Collections.ArrayList

    if ($null -eq $Bytes -or $Bytes.Length -lt 0x200) {
        [void]$missing.Add('file is too small to be a PE image')
        return [pscustomobject]@{ Entries = @(); Missing = @($missing); Bad = @(); Total = 0; PeInfo = $null }
    }
    if ($Bytes.Length -gt 268435456) {
        [void]$missing.Add('file is larger than 256 MB; refusing to scan it')
        return [pscustomobject]@{ Entries = @(); Missing = @($missing); Bad = @(); Total = 0; PeInfo = $null }
    }

    # A plan depends only on the bytes, so cache it by SHA-256. The engine is
    # called several times during one activation; this keeps the UI responsive.
    $hash = Get-Sha256 $Bytes
    if ($script:PlanCache.ContainsKey($hash)) { return $script:PlanCache[$hash] }

    $pe = Get-PeInfo $Bytes
    if (-not $pe.Ok) {
        [void]$missing.Add($pe.Reason)
        return [pscustomobject]@{ Entries = @(); Missing = @($missing); Bad = @(); Total = 0; PeInfo = $pe }
    }

    # PE optional-header CheckSum low word -> 87 E5. This is the marker the
    # known-good registered file carries; IDM does not verify the checksum.
    foreach ($pair in @(@(0x40, 0x87), @(0x41, 0xE5))) {
        $off = $pe.OptOff + $pair[0]
        [void]$plan.Add(@{ Off = $off; Orig = $Bytes[$off]; New = [byte]$pair[1]; Site = 'checksum' })
    }

    # Certificate Table data-directory entry -> zero. Always include the four
    # bytes that are non-zero on current builds (1,2,4,5), plus any other
    # non-zero byte for robustness. All eight end up zero on the known-good
    # registered files, so the result stays byte-identical.
    if ($pe.CertEntry -gt 0) {
        foreach ($delta in @(1, 2, 4, 5)) {
            $off = $pe.CertEntry + $delta
            [void]$plan.Add(@{ Off = $off; Orig = $Bytes[$off]; New = [byte]0; Site = 'certificate-table' })
        }
        foreach ($delta in @(0, 3, 6, 7)) {
            $off = $pe.CertEntry + $delta
            if ($Bytes[$off] -ne 0) {
                [void]$plan.Add(@{ Off = $off; Orig = $Bytes[$off]; New = [byte]0; Site = 'certificate-table' })
            }
        }
    }

    $text = [Text.Encoding]::GetEncoding(28591).GetString($Bytes)

    foreach ($sig in $script:PatchSignatures) {
        $hits = @(Find-PatternOffsets $text $sig.Pattern)
        if ($hits.Count -eq 0 -and $sig.ContainsKey('PatchedPattern') -and $sig.PatchedPattern) {
            $hits = @(Find-PatternOffsets $text $sig.PatchedPattern)
        }
        if ($hits.Count -ne $sig.Count) {
            [void]$missing.Add(('{0} (found {1}, expected {2})' -f $sig.Name, $hits.Count, $sig.Count))
            continue
        }
        foreach ($h in $hits) {
            for ($i = 0; $i -lt $sig.Offsets.Count; $i++) {
                $off = $h + $sig.Offsets[$i]
                if ($off -lt 0 -or $off -ge $Bytes.Length) {
                    [void]$bad.Add(('{0} outside the file' -f $sig.Name))
                    continue
                }
                $cur = $Bytes[$off]
                $orig = [byte]$sig.Orig[$i]
                $new = [byte]$sig.New[$i]
                if ($cur -ne $orig -and $cur -ne $new) {
                    [void]$bad.Add(('{0} at 0x{1:X6}: found 0x{2:X2}, expected 0x{3:X2} or 0x{4:X2}' -f $sig.Name, $off, $cur, $orig, $new))
                }
                [void]$plan.Add(@{ Off = $off; Orig = $orig; New = $new; Site = $sig.Name })
            }
        }
    }

    $result = [pscustomobject]@{
        Entries = @($plan)
        Missing = @($missing)
        Bad     = @($bad)
        Total   = $plan.Count
        PeInfo  = $pe
    }
    if ($script:PlanCache.Count -ge 8) { $script:PlanCache.Clear() }
    $script:PlanCache[$hash] = $result
    return $result
}

# Applies the patch plan + strips the Authenticode certificate table.
# Returns a small report object. Refuses to continue if any byte is unexpected.
function Invoke-PatchBytes {
    param([byte[]]$Bytes, $Patches)

    if (-not $Patches) { throw 'No patch plan supplied.' }

    $already = 0; $changed = 0; $unexpected = 0
    foreach ($p in $Patches) {
        $cur = $Bytes[$p.Off]
        if ($cur -eq $p.New) { $already++; continue }
        if (-not (Test-PatchByte $p $cur)) {
            $unexpected++
            continue
        }
        $Bytes[$p.Off] = [byte]$p.New
        $changed++
    }
    if ($unexpected -gt 0) {
        throw ('Refusing to patch: ' + $unexpected + ' byte(s) were not recognised.')
    }

    $end = Get-EndOfSections $Bytes
    $truncated = $false
    if ($end -gt 0 -and $Bytes.Length -gt $end) {
        $trimmed = New-Object byte[] $end
        [Array]::Copy($Bytes, $trimmed, $end)
        $Bytes = $trimmed
        $truncated = $true
    }

    [pscustomobject]@{
        Bytes      = $Bytes
        Already    = $already
        Changed    = $changed
        Unexpected = $unexpected
        Truncated  = $truncated
        End        = $end
    }
}

function Measure-PatchSites {
    param([byte[]]$Bytes, $Plan)
    if (-not $Plan) { return 0 }
    $recognised = 0
    foreach ($p in $Plan.Entries) {
        if (Test-PatchByte $p $Bytes[$p.Off]) { $recognised++ }
    }
    return $recognised
}

# --------------------------------------------------------------------------
# File I/O
# --------------------------------------------------------------------------
# Writes bytes through a sibling temporary file, verifies the written hash and
# replaces the destination. A crash can never leave a truncated IDMan.exe.
function Write-BytesAtomic {
    param([string]$Path, [byte[]]$Bytes)
    $dir = Split-Path -Parent $Path
    $leaf = Split-Path -Leaf $Path
    $tmp = Join-Path $dir ('.' + $leaf + '.tmp-' + [guid]::NewGuid().ToString('N'))
    $item = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
    $wasReadOnly = $false
    if ($item) {
        $wasReadOnly = $item.IsReadOnly
        if ($wasReadOnly) { $item.IsReadOnly = $false }
    }
    try {
        $fs = [IO.File]::Open($tmp, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        try {
            $fs.Write($Bytes, 0, $Bytes.Length)
            $fs.Flush($true)
        }
        finally { $fs.Dispose() }

        if ((Get-Item -LiteralPath $tmp).Length -ne $Bytes.Length) {
            throw 'Temporary file size does not match the requested data.'
        }
        $expected = Get-Sha256 $Bytes
        $actual = (Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash
        if ($actual -ne $expected) {
            throw 'Temporary file hash does not match the requested data.'
        }

        $replaced = $false
        for ($i = 0; $i -lt 3 -and -not $replaced; $i++) {
            try {
                if (Test-Path -LiteralPath $Path) {
                    [IO.File]::Replace($tmp, $Path, [NullString]::Value)
                }
                else {
                    Move-Item -LiteralPath $tmp -Destination $Path -Force
                }
                $replaced = $true
            }
            catch {
                if ($i -eq 2) {
                    # File.Replace can fail on some filesystems/shares. A direct
                    # copy is not atomic but is still hash-verified afterwards.
                    [IO.File]::Copy($tmp, $Path, $true)
                    $replaced = $true
                }
                else { Start-Sleep -Milliseconds 500 }
            }
        }
        $diskHash = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
        if ($diskHash -ne $expected) {
            throw 'Written file hash does not match the requested data.'
        }
    }
    finally {
        if (Test-Path -LiteralPath $tmp) {
            Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        }
        if ($wasReadOnly) {
            try { (Get-Item -LiteralPath $Path).IsReadOnly = $true } catch { }
        }
    }
}

# --------------------------------------------------------------------------
# Registry helpers
# --------------------------------------------------------------------------
function Get-RegValue {
    param([string]$Path, [string]$Name)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    try {
        $p = Get-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction Stop
        if ($null -eq $p) { return $null }
        $prop = $p.PSObject.Properties[$Name]
        if ($null -eq $prop) { return $null }
        return $prop.Value
    }
    catch { return $null }
}

function Set-RegString {
    param([string]$Path, [string]$Name, [string]$Value)
    try {
        if (-not (Test-Path -LiteralPath $Path)) { New-Item -Path $Path -Force -ErrorAction Stop | Out-Null }
        New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType String -Force -ErrorAction Stop | Out-Null
        return $true
    }
    catch {
        Say ('        warning: could not write ' + $Path + '\' + $Name) 'Yellow'
        return $false
    }
}

function Set-RegDword {
    param([string]$Path, [string]$Name, [int]$Value)
    try {
        if (-not (Test-Path -LiteralPath $Path)) { New-Item -Path $Path -Force -ErrorAction Stop | Out-Null }
        New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType DWord -Force -ErrorAction Stop | Out-Null
        return $true
    }
    catch {
        Say ('        warning: could not write ' + $Path + '\' + $Name) 'Yellow'
        return $false
    }
}

function Remove-RegValue {
    param([string]$Path, [string]$Name)
    try {
        if (Test-Path -LiteralPath $Path) {
            Remove-ItemProperty -Path $Path -Name $Name -ErrorAction SilentlyContinue
        }
        return $true
    }
    catch { return $false }
}

# Captures whether each value exists and its exact current value. Missing is
# different from empty: restore must delete values that did not exist before.
function Get-RegSnapshot {
    param($Targets = $script:RegTargets)
    $snap = New-Object System.Collections.ArrayList
    foreach ($t in $Targets) {
        $exists = $false
        $value = $null
        if (Test-Path -LiteralPath $t.Path) {
            try {
                $p = Get-ItemProperty -LiteralPath $t.Path -Name $t.Name -ErrorAction Stop
                $prop = if ($p) { $p.PSObject.Properties[$t.Name] } else { $null }
                if ($null -ne $prop) { $exists = $true; $value = $prop.Value }
            }
            catch { }
        }
        [void]$snap.Add([pscustomobject]@{
            Path   = $t.Path
            Name   = $t.Name
            Kind   = $t.Kind
            Exists = $exists
            Value  = $value
        })
    }
    return @($snap)
}

# True when the registry already looks like this activator's own output, so a
# "pre-activation" backup cannot be reconstructed. On a machine activated by an
# older version there is no saved snapshot, and inventing one from the current
# (already modified) state would make "restore" claim to undo changes it never
# saw. In that case restore uses its documented fallback instead.
function Test-ActivationState {
    param($Snapshot)
    $user = if ($env:USERNAME) { $env:USERNAME } else { [Environment]::UserName }
    $map = @{}
    foreach ($item in @($Snapshot)) { $map[$item.Name] = $item }
    if (-not $map.ContainsKey('FName') -or -not $map['FName'].Exists) { return $false }
    if ([string]$map['FName'].Value -ne $user) { return $false }
    if ($map.ContainsKey('LName') -and $map['LName'].Exists -and
        -not [string]::IsNullOrEmpty([string]$map['LName'].Value)) { return $false }
    if (-not $map.ContainsKey('Registered') -or -not $map['Registered'].Exists -or
        [int]$map['Registered'].Value -ne 1) { return $false }
    # A real licence keeps its Serial. The activator removes it, and IDM
    # regenerates idmvers itself, so idmvers is not a useful signal here.
    if ($map.ContainsKey('Serial') -and $map['Serial'].Exists) { return $false }
    # LstCheck is only a hint and may already be today's date after a restore,
    # so it is not part of the activation fingerprint.
    if (-not $map.ContainsKey('AdvIntDriverEnabled2') -or -not $map['AdvIntDriverEnabled2'].Exists -or
        [int]$map['AdvIntDriverEnabled2'].Value -ne 1) { return $false }
    return $true
}

function Save-RegBackup {
    param([string]$Path = $script:RegBackupFile, $Targets = $script:RegTargets)
    if (Test-Path -LiteralPath $Path) { return 'exists' }
    $snapshot = @(Get-RegSnapshot $Targets)
    if (Test-ActivationState $snapshot) { return 'activated' }
    $payload = [pscustomobject]@{
        Version = 1
        Created = (Get-Date).ToString('o', $script:Invariant)
        Values  = $snapshot
    }
    try {
        $payload | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $Path -Encoding UTF8 -ErrorAction Stop
        return 'saved'
    }
    catch {
        Say ('        warning: could not save the registry backup: ' + $_.Exception.Message) 'Yellow'
        return 'failed'
    }
}

function Restore-RegBackup {
    param([string]$Path = $script:RegBackupFile)
    if (-not (Test-Path -LiteralPath $Path)) { return $false }
    try {
        $payload = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
    }
    catch {
        Say ('        warning: could not read the registry backup: ' + $_.Exception.Message) 'Yellow'
        return $false
    }
    $ok = 0
    $failed = 0
    foreach ($item in @($payload.Values)) {
        if ($item.Exists) {
            if ($item.Kind -eq 'DWord') {
                if (Set-RegDword $item.Path $item.Name ([int]$item.Value)) { $ok++ } else { $failed++ }
            }
            else {
                if (Set-RegString $item.Path $item.Name ([string]$item.Value)) { $ok++ } else { $failed++ }
            }
        }
        else {
            if (Remove-RegValue $item.Path $item.Name) { $ok++ } else { $failed++ }
        }
    }
    if ($failed -eq 0) {
        Remove-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
        return $true
    }
    Say ('        warning: ' + $failed + ' registry value(s) could not be restored.') 'Yellow'
    return $false
}

# --------------------------------------------------------------------------
# IDM discovery
# --------------------------------------------------------------------------
function Add-IdmCandidate {
    param([string]$Dir)
    if ([string]::IsNullOrWhiteSpace($Dir)) { return }
    $Dir = $Dir.Trim().Trim('"')
    if (-not (Test-Path -LiteralPath $Dir -PathType Container)) { return }
    if (-not (Test-Path -LiteralPath (Join-Path $Dir 'IDMan.exe') -PathType Leaf)) { return }
    $script:IdmCandidates += $Dir
}

function Get-IdmCandidates {
    $script:IdmCandidates = @()

    if ($IdmPath) {
        $p = $IdmPath.Trim().Trim('"')
        if (Test-Path -LiteralPath $p -PathType Leaf) {
            Add-IdmCandidate (Split-Path -Parent $p)
        }
        elseif (Test-Path -LiteralPath $p -PathType Container) {
            Add-IdmCandidate $p
        }
    }

    $exePath = Get-RegValue $script:HkcuIdm 'ExePath'
    if ($exePath) { Add-IdmCandidate (Split-Path -Parent $exePath) }

    $appPaths = @(
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\IDMan.exe'
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\IDMan.exe'
        'HKLM:\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\App Paths\IDMan.exe'
    )
    foreach ($key in $appPaths) {
        try {
            $value = (Get-Item -LiteralPath $key -ErrorAction Stop).GetValue('')
            if ($value) { Add-IdmCandidate (Split-Path -Parent ($value.Trim('"'))) }
        }
        catch { }
    }

    $uninstallKeys = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
        'HKLM:\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall'
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
    )
    foreach ($root in $uninstallKeys) {
        if (-not (Test-Path -LiteralPath $root)) { continue }
        foreach ($key in @(Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue)) {
            try {
                $props = Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction Stop
                if ($props.DisplayName -notmatch 'Internet Download Manager') { continue }
                if ($props.InstallLocation) { Add-IdmCandidate $props.InstallLocation }
                foreach ($candidate in @($props.DisplayIcon, $props.UninstallString)) {
                    if (-not $candidate) { continue }
                    $clean = ($candidate -replace '^"', '' -replace '",?\d*$', '' -replace ',\d+$', '')
                    Add-IdmCandidate (Split-Path -Parent $clean)
                }
            }
            catch { }
        }
    }

    if (${env:ProgramFiles(x86)}) { Add-IdmCandidate (Join-Path ${env:ProgramFiles(x86)} 'Internet Download Manager') }
    if ($env:ProgramFiles) { Add-IdmCandidate (Join-Path $env:ProgramFiles 'Internet Download Manager') }
}

function Find-Idm {
    Get-IdmCandidates
    $seen = @{}
    foreach ($candidate in $script:IdmCandidates) {
        $key = $candidate.ToLowerInvariant()
        if ($seen.ContainsKey($key)) { continue }
        $seen[$key] = $true
        $exe = Join-Path $candidate 'IDMan.exe'
        if (Test-Path -LiteralPath $exe -PathType Leaf) {
            $script:IDMDir = $candidate
            $script:IDMExe = $exe
            $script:IDMBak = Join-Path $candidate 'IDMan.exe.BAK'
            return $true
        }
    }
    $script:IDMDir = $null
    $script:IDMExe = $null
    $script:IDMBak = $null
    return $false
}

$null = Find-Idm

function Get-MissingIntegrationFiles {
    $missing = @()
    if (-not $script:IDMDir) { return ,$missing }
    foreach ($f in $script:IntegrationFiles) {
        if (-not (Test-Path -LiteralPath (Join-Path $script:IDMDir $f))) { $missing += $f }
    }
    return ,$missing
}

# --------------------------------------------------------------------------
# Backups
# --------------------------------------------------------------------------
function Get-IdmBackupFiles {
    if (-not $script:IDMDir) { return @() }
    return @(Get-ChildItem -LiteralPath $script:IDMDir -Filter 'IDMan.exe.BAK*' -File -ErrorAction SilentlyContinue |
        Sort-Object @{ Expression = { if ($_.Name -eq 'IDMan.exe.BAK') { 0 } else { 1 } } }, Name)
}

# True when the backup is a pristine, signed IDM build the engine understands.
# A patched file loses its Authenticode signature, so Valid + a complete plan +
# every site at its original byte is a strong "safe to restore" signal.
function Test-PristineBackup {
    param([string]$Path)
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return $false }
    try {
        if ((Get-AuthenticodeSignature -LiteralPath $Path).Status -ne 'Valid') { return $false }
        $bytes = [IO.File]::ReadAllBytes($Path)
        $plan = Get-PatchPlan $bytes
        if ($plan.Missing.Count -gt 0 -or $plan.Bad.Count -gt 0) { return $false }
        return ((Measure-PatchSites $bytes $plan) -eq $plan.Total)
    }
    catch { return $false }
}

function Find-BackupForVersion {
    param([string]$Version)
    foreach ($candidate in @(Get-IdmBackupFiles)) {
        if (-not (Test-PristineBackup $candidate.FullName)) { continue }
        if (-not $Version -or (Get-IdmVersion $candidate.FullName) -eq $Version) {
            return $candidate.FullName
        }
    }
    return $null
}

function Find-AnyPristineBackup {
    foreach ($candidate in @(Get-IdmBackupFiles)) {
        if (Test-PristineBackup $candidate.FullName) { return $candidate.FullName }
    }
    return $null
}

function Backup-CurrentIdm {
    if (-not $script:IDMBak) { return $false }
    if (-not (Test-PristineBackup $script:IDMExe)) { return $false }
    try {
        Copy-Item -LiteralPath $script:IDMExe -Destination $script:IDMBak -Force -ErrorAction Stop
        return (Test-PristineBackup $script:IDMBak)
    }
    catch { return $false }
}

function Archive-OldBackup {
    param([string]$Version)
    if (-not $script:IDMBak -or -not (Test-Path -LiteralPath $script:IDMBak)) { return }
    $safe = ($Version -replace '[^0-9]', '')
    if (-not $safe) { $safe = 'unknown' }
    $archive = $script:IDMBak + '.' + $safe
    if (Test-Path -LiteralPath $archive) {
        $archive = $archive + '.' + (Get-Date).ToString('yyyyMMddHHmmss', $script:Invariant)
    }
    Move-Item -LiteralPath $script:IDMBak -Destination $archive -Force -ErrorAction SilentlyContinue
}

function Restore-BinaryFromBackup {
    param([string]$BackupPath)
    if (-not (Test-PristineBackup $BackupPath)) { throw 'The backup is not a pristine, signed IDM build.' }
    $bytes = [IO.File]::ReadAllBytes($BackupPath)
    Write-BytesAtomic -Path $script:IDMExe -Bytes $bytes
    $expected = Get-Sha256 $bytes
    $actual = (Get-FileHash -LiteralPath $script:IDMExe -Algorithm SHA256).Hash
    if ($actual -ne $expected) { throw 'Restored file hash does not match the backup.' }
    if ((Get-AuthenticodeSignature -LiteralPath $script:IDMExe).Status -ne 'Valid') {
        throw 'Restored file does not carry a valid Authenticode signature.'
    }
}

# --------------------------------------------------------------------------
# Download / install
# --------------------------------------------------------------------------
function Test-TonecInstaller {
    param([string]$Path)
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return $false }
    try {
        $sig = Get-AuthenticodeSignature -LiteralPath $Path -ErrorAction Stop
        if ($sig.Status -ne 'Valid') { return $false }
        $cert = $sig.SignerCertificate
        if (-not $cert) { return $false }
        if ($cert.Subject -notmatch 'CN=Tonec Inc\.') { return $false }
        return $true
    }
    catch { return $false }
}

function Invoke-DownloadVerified {
    param(
        [string]$Url,
        [string]$OutFile,
        [string]$ExpectedSha256,
        [switch]$ReuseIfValid,
        [int]$TimeoutSec = 600
    )
    if ($script:NoNetwork) { throw 'Downloads are disabled by -NoNetwork.' }

    $valid = $false
    if (Test-Path -LiteralPath $OutFile) {
        $hash = (Get-FileHash -LiteralPath $OutFile -Algorithm SHA256).Hash
        if ($ExpectedSha256) {
            $valid = ($hash -eq $ExpectedSha256)
        }
        else {
            $valid = (Test-TonecInstaller $OutFile)
        }
    }
    if ($valid -and $ReuseIfValid) { return $OutFile }

    $lastError = $null
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            if (Test-Path -LiteralPath $OutFile) { Remove-Item -LiteralPath $OutFile -Force -ErrorAction SilentlyContinue }
            Invoke-WebRequest -Uri $Url -OutFile $OutFile -UseBasicParsing -TimeoutSec $TimeoutSec `
                -MaximumRedirection 5 -Headers @{ 'User-Agent' = $script:UserAgent } -ErrorAction Stop
            if ($ExpectedSha256) {
                $hash = (Get-FileHash -LiteralPath $OutFile -Algorithm SHA256).Hash
                if ($hash -ne $ExpectedSha256) { throw ('SHA-256 mismatch (got ' + $hash + ')') }
            }
            if (-not (Test-TonecInstaller $OutFile)) { throw 'Authenticode signature is not a valid Tonec signature.' }
            return $OutFile
        }
        catch {
            $lastError = $_.Exception.Message
            if (Test-Path -LiteralPath $OutFile) { Remove-Item -LiteralPath $OutFile -Force -ErrorAction SilentlyContinue }
            if ($attempt -lt 3) { Start-Sleep -Seconds 2 }
        }
    }
    throw ('Could not download a verified installer: ' + $lastError)
}

function Stop-Idm {
    $names = @('IDMan', 'IDMBroker')
    $procs = @(Get-Process -Name $names -ErrorAction SilentlyContinue)
    foreach ($p in $procs) { try { [void]$p.CloseMainWindow() } catch { } }
    $deadline = (Get-Date).AddSeconds(5)
    while ((Get-Date) -lt $deadline) {
        $remaining = @(Get-Process -Name $names -ErrorAction SilentlyContinue)
        if ($remaining.Count -eq 0) { break }
        Start-Sleep -Milliseconds 250
    }
    Get-Process -Name $names -ErrorAction SilentlyContinue |
        Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 300
}

function Wait-ForIdmInstalled {
    param([int]$Seconds = 60)
    for ($i = 0; $i -lt $Seconds; $i++) {
        if (Find-Idm) { return $true }
        Start-Sleep -Seconds 1
    }
    return $false
}

function Install-IdmPackage {
    param($Package)
    if ($script:NoNetwork) { throw 'Downloads are disabled by -NoNetwork.' }

    $file = Join-Path $WorkDir (Split-Path -Leaf ([uri]$Package.Url).AbsolutePath)
    Say ('  Downloading ' + $Package.Label + ' ...') 'Yellow'
    Say ('  Source : ' + $Package.Url) 'DarkGray'
    $null = Invoke-DownloadVerified -Url $Package.Url -OutFile $file `
        -ExpectedSha256 $Package.Sha256 -ReuseIfValid:([bool]$Package.Sha256)
    Say '  Installer verified (Tonec signature' + $(if ($Package.Sha256) { ' + SHA-256' } else { '' }) + ').' 'Green'

    Stop-Idm
    Say '  Running the installer silently (/skipdlgs) ...' 'Gray'
    $p = Start-Process -FilePath $file -ArgumentList '/skipdlgs' -Wait -PassThru
    if ($null -eq $p) { throw 'The installer did not start.' }
    try { $p.Refresh() } catch { }
    Say ('  installer exit code: ' + $p.ExitCode) 'DarkGray'
    if ($p.ExitCode -ne 0 -and $p.ExitCode -ne 3010) {
        throw ('installer exit code ' + $p.ExitCode)
    }

    if (-not (Wait-ForIdmInstalled 60)) {
        throw 'IDM was not found after the installer finished.'
    }
    $ver = Get-IdmVersion $script:IDMExe
    if ($Package.MinVersion -and (Test-VersionOlder $ver $Package.MinVersion)) {
        throw ('Installer produced an older build than expected: ' + $ver)
    }
    $plan = Get-PatchPlan ([IO.File]::ReadAllBytes($script:IDMExe))
    if ($plan.Missing.Count -gt 0 -or $plan.Bad.Count -gt 0) {
        throw ('Installed build ' + $ver + ' is not recognised by the patch engine.')
    }
    Say ('  installed: ' + (Format-Version $ver) + '  (' + $plan.Total + ' patch bytes)') 'DarkGray'
}

function Install-LatestIdm {
    param($Release)
    $package = [pscustomobject]@{
        Label      = ('6.43 build ' + $Release.Build + ' (official)')
        Url        = $Release.Url
        Sha256     = $null
        MinVersion = $Release.Version
    }
    Install-IdmPackage $package
}

function Install-KnownGoodIdm {
    if ($script:NoNetwork) { throw 'Downloads are disabled by -NoNetwork.' }
    $errors = New-Object System.Collections.ArrayList
    foreach ($package in $script:FallbackPackages) {
        try {
            Say ('  Trying ' + $package.Label + ' ...') 'DarkGray'
            Install-IdmPackage $package
            return
        }
        catch {
            [void]$errors.Add($package.Label + ': ' + $_.Exception.Message)
            Say ('  ' + $package.Label + ' failed: ' + $_.Exception.Message) 'Yellow'
        }
    }
    throw ('Could not install a verified IDM build. ' + ($errors -join ' | '))
}

# --------------------------------------------------------------------------
# Update discovery
# --------------------------------------------------------------------------
function Get-LatestIdmRelease {
    if ($script:NoUpdate) { return $null }
    for ($attempt = 1; $attempt -le 2; $attempt++) {
        try {
            $html = (Invoke-WebRequest -Uri $script:DownloadPage -UseBasicParsing -TimeoutSec 30 `
                -MaximumRedirection 5 -Headers @{ 'User-Agent' = $script:UserAgent }).Content
            $found = [regex]::Matches($html, '(?i)idman643build(\d+)\.exe')
            if ($found.Count -eq 0) { return $null }
            $build = ($found | ForEach-Object { [int]$_.Groups[1].Value } | Measure-Object -Maximum).Maximum
            $url = $script:DownloadBase + 'idman643build' + $build + '.exe'
            $urlMatch = [regex]::Match($html, '(?i)https?://[^"''\s<>]+/idman643build' + $build + '\.exe')
            if ($urlMatch.Success) { $url = $urlMatch.Value }
            return [pscustomobject]@{
                Build   = $build
                Version = ('6, 43, ' + $build)
                Url     = $url
            }
        }
        catch {
            Say-LogOnly ('  update check attempt ' + $attempt + ' failed: ' + $_.Exception.Message)
            if ($attempt -lt 2) { Start-Sleep -Milliseconds 800 }
        }
    }
    return $null
}

function Ask-YesNo {
    param([string]$Question, [bool]$DefaultYes = $true)
    if ($env:IDM_CLEAN_ASSUME_YES -eq '1') { return $true }
    if ($env:IDM_CLEAN_ASSUME_YES -eq '0') { return $false }
    if ([Console]::IsInputRedirected) { return $DefaultYes }
    $suffix = if ($DefaultYes) { ' [Y/n] ' } else { ' [y/N] ' }
    try { $answer = Read-Host ($Question + $suffix) }
    catch { return $DefaultYes }
    if ([string]::IsNullOrWhiteSpace($answer)) { return $DefaultYes }
    return [bool]($answer -match '^(?i)\s*y(es)?\s*$')
}

# Ensures IDM is installed and offers an update when the official page lists a
# newer build. Returns the installed version string, or $null when the user
# cancels. Install/update failures fall back to the pinned installers.
function Invoke-IdmPreflight {
    Say '  [0/7] Preparing Internet Download Manager ...'
    $null = Find-Idm
    $installed = if ($script:IDMExe -and (Test-Path -LiteralPath $script:IDMExe)) { Get-IdmVersion $script:IDMExe } else { $null }
    $latest = if ($script:NoUpdate) { $null } else { Get-LatestIdmRelease }

    if (-not $installed) {
        Say '        Internet Download Manager is not installed.' 'Yellow'
        if ($script:PreviewOnly) {
            if ($script:NoNetwork) {
                Say '        preview: -NoNetwork would stop here; IDM is missing.' 'Yellow'
            }
            elseif ($latest) {
                Say ('        preview: activate would install IDM ' + (Format-BuildLabel $latest.Version) + '.') 'Yellow'
            }
            else {
                Say '        preview: activate would install the known-good 6.43 build 20.' 'Yellow'
            }
            return $null
        }
        if ($script:NoNetwork) {
            throw 'IDM is not installed and -NoNetwork was specified.'
        }
        $install = $true
        if ($latest) {
            $install = Ask-YesNo ('        Install IDM ' + (Format-BuildLabel $latest.Version) + ' and activate it?')
        }
        else {
            $install = Ask-YesNo '        Install the known-good IDM 6.43 build 20 and activate it?'
        }
        if (-not $install) {
            Say '        cancelled; nothing was changed.' 'Gray'
            return $null
        }
        try {
            if ($latest) { Install-LatestIdm $latest }
            else { Install-KnownGoodIdm }
            $installed = Get-IdmVersion $script:IDMExe
            Say ('        installed: ' + (Format-Version $installed)) 'DarkGray'
        }
        catch {
            Say ('        latest install failed: ' + $_.Exception.Message) 'Yellow'
            Say '        falling back to the known-good installers ...' 'Yellow'
            try {
                Install-KnownGoodIdm
                $installed = Get-IdmVersion $script:IDMExe
                Say ('        installed: ' + (Format-Version $installed)) 'DarkGray'
            }
            catch {
                throw ('Could not install IDM: ' + $_.Exception.Message)
            }
        }
    }
    elseif ($latest -and (Test-VersionOlder $installed $latest.Version)) {
        Say ('        installed build : ' + (Format-Version $installed)) 'Yellow'
        Say ('        latest build    : ' + (Format-BuildLabel $latest.Version)) 'Yellow'
        if ($script:PreviewOnly) {
            Say '        preview: activate would offer to update, then continue.' 'Yellow'
        }
        elseif (Ask-YesNo '        Update IDM to the latest build and continue?') {
            try {
                Install-LatestIdm $latest
                $installed = Get-IdmVersion $script:IDMExe
                Say ('        updated: ' + (Format-Version $installed)) 'DarkGray'
            }
            catch {
                Say ('        update failed: ' + $_.Exception.Message) 'Yellow'
                Say '        continuing with the installed build.' 'Gray'
            }
        }
        else {
            Say '        continuing with the installed build.' 'Gray'
        }
    }
    elseif ($latest) {
        Say ('        IDM ' + (Format-Version $installed) + ' is up to date.') 'DarkGray'
    }
    elseif ($script:NoUpdate) {
        Say ('        update check skipped' + $(if ($script:NoNetwork) { ' (offline mode)' } else { '' }) + '.') 'DarkGray'
    }
    else {
        Say ('        IDM ' + (Format-Version $installed) + ' (could not check for a newer build).') 'DarkGray'
    }

    Say ''
    return $installed
}

# --------------------------------------------------------------------------
# Reports
# --------------------------------------------------------------------------
function Write-PatchReport {
    param([string]$Label, [string]$Path)
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) {
        Say ('  ' + $Label + ': not present') 'DarkGray'
        return
    }
    try {
        $bytes = [IO.File]::ReadAllBytes($Path)
        $pe = Get-PeInfo $bytes
        $hash = Get-Sha256 $bytes
        $ver = Get-IdmVersion $Path
        $plan = Get-PatchPlan $bytes
        $sig = (Get-AuthenticodeSignature -LiteralPath $Path).Status

        Say ('  ' + $Label)
        Say ('    path        : ' + $Path)
        Say ('    version     : ' + (Format-Version $ver))
        Say ('    size        : ' + $bytes.Length + ' bytes' + $(if ($pe.Ok) { ' (image end ' + $pe.End + ')' } else { '' }))
        Say ('    modified    : ' + (Get-Item -LiteralPath $Path).LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'))
        Say ('    SHA-256     : ' + $hash)
        Say ('    signature   : ' + $sig)
        if ($script:KnownGood.ContainsKey($hash)) {
            Say ('    reference   : pristine ' + $script:KnownGood[$hash].Label + ' (expected patched ' + $script:KnownGood[$hash].Patched.Substring(0, 12) + '...)') 'DarkGray'
        }
        elseif ($script:KnownPatched.ContainsKey($hash)) {
            Say ('    reference   : known-good patched ' + $script:KnownPatched[$hash]) 'DarkGray'
        }
        if ($pe.Ok) {
            $checksum = $pe.Checksum
            Say ('    checksum    : offset 0x{0:X6}  {1} {2} {3} {4}' -f $checksum,
                $bytes[$checksum].ToString('X2'), $bytes[$checksum + 1].ToString('X2'),
                $bytes[$checksum + 2].ToString('X2'), $bytes[$checksum + 3].ToString('X2'))
        }
        else {
            Say ('    PE          : ' + $pe.Reason) 'Yellow'
        }

        if ($plan.Missing.Count -gt 0) {
            Say ('    patch sites : not recognised for this build (' + $plan.Total + ' / ' + $script:BaseSiteCount + ' bytes found)') 'Yellow'
            foreach ($m in $plan.Missing) { Say ('      missing   : ' + $m) 'Yellow' }
            foreach ($b in $plan.Bad) { Say ('      bad       : ' + $b) 'Yellow' }
            Say ''
            return
        }

        $origCount = 0; $newCount = 0; $mismatches = @()
        foreach ($p in $plan.Entries) {
            $cur = $bytes[$p.Off]
            if ($cur -eq $p.New) { $newCount++ }
            elseif (Test-PatchByte $p $cur) { $origCount++ }
            else { $mismatches += [pscustomobject]@{ Off = $p.Off; Orig = $p.Orig; New = $p.New; Actual = $cur } }
        }
        Say ('    patch sites : ' + ($origCount + $newCount) + ' / ' + $plan.Total + ' recognised (original ' + $origCount + ', already patched ' + $newCount + ', unknown ' + $mismatches.Count + ')')
        foreach ($m in $mismatches) {
            Say ('    MISMATCH 0x{0:X6}  expected 0x{1:X2} or 0x{2:X2}, found 0x{3:X2}' -f $m.Off, $m.Orig, $m.New, $m.Actual) 'Yellow'
            $lo = [Math]::Max(0, $m.Off - 8)
            $hi = [Math]::Min($bytes.Length - 1, $m.Off + 8)
            Say ('      context : ' + (($bytes[$lo..$hi] | ForEach-Object { $_.ToString('X2') }) -join ' ')) 'DarkGray'
        }
        Say ''
    }
    catch {
        Say ('  ' + $Label + ': could not read it (' + $_.Exception.Message + ')') 'Yellow'
        Say ''
    }
}

function Write-RegistryPreview {
    Say '  Registry changes that activate would make:'
    foreach ($t in $script:RegTargets) {
        $current = Get-RegValue $t.Path $t.Name
        $currentText = if ($null -eq $current) { '<absent>' } elseif ($t.Name -eq 'FName') { Mask-Name ([string]$current) } else { [string]$current }
        $newText = switch ($t.Name) {
            'FName' { Mask-Name $env:USERNAME }
            'LName' { '<empty>' }
            'Registered' { '1' }
            'idmvers' { '<removed>' }
            'Serial' { '<removed>' }
            'LstCheck' { $script:FarFutureDate }
            'AdvIntDriverEnabled2' { '1' }
            default { '?' }
        }
        Say ('    {0,-22} {1} -> {2}' -f $t.Name, $currentText, $newText) 'DarkGray'
    }
    Say ''
}

# --------------------------------------------------------------------------
# Elevation
# --------------------------------------------------------------------------
$NeedsAdmin = ($Mode -in @('activate', 'restore')) -and -not $script:PreviewOnly

if ($NeedsAdmin -and -not (Test-Admin) -and -not $Elevated) {
    if (-not $PSCommandPath) {
        Fail 'The activator must be run from a real file so it can elevate. Use IDM_Clean_Activate.cmd.'
        exit 1
    }
    Say 'Requesting administrator rights (UAC prompt)...' 'Yellow'
    try {
        Remove-Item -LiteralPath $LogFile -ErrorAction SilentlyContinue
        if ($PSVersionTable.PSEdition -eq 'Core') {
            $script:PowerShellExe = Join-Path $PSHOME 'pwsh.exe'
        }
        else {
            $script:PowerShellExe = Join-Path $PSHOME 'powershell.exe'
        }
        if (-not (Test-Path -LiteralPath $script:PowerShellExe)) {
            $script:PowerShellExe = 'powershell.exe'
        }
        $argList = @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass',
            '-File', ('"' + $PSCommandPath + '"'),
            '-Mode', $Mode, '-Elevated'
        )
        if ($Force) { $argList += '-Force' }
        if ($Preview) { $argList += '-Preview' }
        if ($NoUpdate) { $argList += '-NoUpdate' }
        if ($NoNetwork) { $argList += '-NoNetwork' }
        if ($IdmPath) { $argList += @('-IdmPath', ('"' + $IdmPath + '"')) }
        $proc = Start-Process -FilePath $script:PowerShellExe -ArgumentList $argList `
            -Verb RunAs -Wait -PassThru -ErrorAction Stop
        if (Test-Path -LiteralPath $LogFile) {
            Say ''
            Get-Content -LiteralPath $LogFile | ForEach-Object { Write-Host $_ }
        }
        else {
            Say 'The elevated run produced no log output.' 'Yellow'
        }
        exit $proc.ExitCode
    }
    catch {
        Fail 'Administrator rights were not granted (UAC cancelled).'
        exit 1
    }
}

# --------------------------------------------------------------------------
# Banner
# --------------------------------------------------------------------------
Rotate-Log
if ($Mode -ne 'status') {
    Say ''
    Say '  ============================================================' 'Cyan'
    Say ('   IDM Clean Activate v' + $script:Version) 'Cyan'
    Say '  ============================================================' 'Cyan'
    if ($script:PreviewOnly) {
        Say '   PREVIEW MODE - nothing will be changed.' 'Yellow'
    }
    if ($script:NoNetwork) {
        Say '   OFFLINE MODE - no downloads or update checks.' 'Yellow'
    }
    Say ''
}
Write-LogHeader

# --------------------------------------------------------------------------
# Modes
# --------------------------------------------------------------------------
try {
switch ($Mode) {

    'help' {
        Say 'Usage: IDM_Clean_Activate.cmd [-Mode activate|preview|status|restore|selftest|diag|watch|help] [options]' 'White'
        Say ''
        Say '  activate   Install/update IDM if needed, patch, register, verify (default)' 'Gray'
        Say '  preview    Show what activate would do; write nothing' 'Gray'
        Say '  status     Show current registration state' 'Gray'
        Say '  restore    Restore IDMan.exe and the saved registry values' 'Gray'
        Say '  selftest   Check the patch engine against known-good files' 'Gray'
        Say '  diag       Print a full diagnostic report' 'Gray'
        Say '  watch      Watch IDMan.exe for changes (default 120 seconds)' 'Gray'
        Say ''
        Say '  -Preview        Same as -Mode preview (-WhatIf also works)' 'Yellow'
        Say '  -NoUpdate       Skip the online update check' 'Yellow'
        Say '  -NoNetwork      Skip update checks and refuse downloads' 'Yellow'
        Say '  -Force          Skip the automatic fallback install; never forces an' 'Yellow'
        Say '                  unknown binary (it still refuses in that case)' 'DarkGray'
        Say '  -IdmPath PATH   Use a specific IDMan.exe or IDM folder' 'Yellow'
        Say '  -Seconds N      Watch duration for -Mode watch (1-3600)' 'Yellow'
        Say ''
        Say '  activate asks before updating an older IDM build.' 'Gray'
        Say '  restore puts back the registry values saved before the first activation.' 'Gray'
        exit 0
    }

    'status' {
        if (-not $script:IDMExe -or -not (Test-Path -LiteralPath $script:IDMExe)) {
            Fail 'Internet Download Manager was not found.'
            exit 1
        }
        $bytes = [IO.File]::ReadAllBytes($script:IDMExe)
        $pe = Get-PeInfo $bytes
        $ver = Get-IdmVersion $script:IDMExe
        $plan = Get-PatchPlan $bytes
        $supported = ($plan.Missing.Count -eq 0 -and $plan.Bad.Count -eq 0)
        $patched = 0
        if ($supported) {
            foreach ($p in $plan.Entries) { if ($bytes[$p.Off] -eq $p.New) { $patched++ } }
        }
        $sig = (Get-AuthenticodeSignature -LiteralPath $script:IDMExe).Status
        $lstCheck = Get-RegValue $script:HkcuIdm 'LstCheck'
        $idmvers = Get-RegValue $script:HkcuIdm 'idmvers'
        $registered = Get-RegValue $script:HkcuIdm 'Registered'
        $licence = if ($idmvers -match 'Full') { 'Full' } elseif ($idmvers -match 'Trial') { 'Trial' } else { 'unknown' }
        $stripped = ($pe.Ok -and $bytes.Length -eq $pe.End)
        $backup = Find-BackupForVersion $ver
        if (-not $backup) { $backup = Find-AnyPristineBackup }

        Say ('  IDM folder      : ' + $script:IDMDir)
        Say ('  IDMan.exe build : ' + (Format-Version $ver) + $(if ($supported) { '  (signatures matched)' } else { '  (NOT recognised)' }))
        Say ('  IDMan.exe size  : ' + $bytes.Length + ' bytes' + $(if ($pe.Ok) { ' (image end ' + $pe.End + ')' } else { '' }))
        Say ('  Patched bytes   : ' + $(if ($supported) { "$patched / $($plan.Total)" } else { 'n/a - signatures did not match' }))
        Say ('  Signature       : ' + $sig)
        Say ('  Licence         : ' + $licence + $(if ($idmvers) { '  (' + $idmvers + ')' } else { '' }))
        Say ('  FName           : ' + (Mask-Name ([string](Get-RegValue $script:HkcuIdm 'FName'))) + '  (your Windows account)')
        $lname = Get-RegValue $script:HkcuIdm 'LName'
        Say ('  LName           : ' + $(if ($null -eq $lname) { '<absent>' } elseif ([string]::IsNullOrEmpty([string]$lname)) { '<empty>' } else { '<set>' }))
        Say ('  Registered      : ' + $(if ($null -eq $registered) { '<absent>' } else { $registered }))
        Say ('  idmvers         : ' + $(if ($null -eq $idmvers) { '<absent>' } else { $idmvers }))
        Say ('  AdvIntDriver    : ' + $(if ($null -eq (Get-RegValue $script:HklmIdm 'AdvIntDriverEnabled2')) { '<absent>' } else { Get-RegValue $script:HklmIdm 'AdvIntDriverEnabled2' }))
        Say ('  Update check    : last recorded ' + $(if ($null -eq $lstCheck) { '<absent>' } else { $lstCheck }) + ' (best-effort hint only)')
        Say ('  Backup          : ' + $(if ($backup) { (Split-Path -Leaf $backup) + '  (' + (Format-Version (Get-IdmVersion $backup)) + ', pristine)' } else { 'none found' }))
        Say ('  Registry backup : ' + $(if (Test-Path -LiteralPath $script:RegBackupFile) { 'saved' } else { 'not saved' }))
        $missingIntegration = Get-MissingIntegrationFiles
        if ($missingIntegration.Count -eq 0) {
            Say ('  Integration     : OK (' + $script:IntegrationFiles.Count + '/' + $script:IntegrationFiles.Count + ' required files present)') 'DarkGray'
        }
        else {
            Say ('  Integration     : MISSING ' + $missingIntegration.Count + ' - ' + ($missingIntegration -join ', ')) 'Yellow'
        }
        Say ('  Log             : ' + $LogFile) 'DarkGray'
        Say ''

        $binaryOk = ($supported -and $patched -eq $plan.Total -and $stripped)
        $registryOk = ($registered -eq 1)
        if ($binaryOk -and $registryOk -and $licence -eq 'Full') {
            Say '  VERDICT: REGISTERED - binary patched, registry set, licence reports Full.' 'Green'
        }
        elseif ($binaryOk -and $registryOk) {
            Say '  VERDICT: PATCHED - run activate to confirm the live licence.' 'Yellow'
        }
        elseif (-not $supported) {
            Say '  VERDICT: this build''s code layout is not recognised (nothing was changed).' 'Red'
            Say '           Run "diag" and send the output to add support for this build.' 'Gray'
        }
        else {
            Say '  VERDICT: binary is NOT fully patched. Run with no options to activate.' 'Yellow'
        }
        if ($missingIntegration.Count -gt 0) {
            Say ''
            Say ('  IDM will show "cannot find ' + $missingIntegration.Count + ' file(s)" at startup.') 'Yellow'
            Say '  Fix: run the official installer for this build with /skipdlgs,' 'Gray'
            Say '  then run this activator again. Your licence is not lost.' 'Gray'
        }
        if ($binaryOk -and $registryOk -and $licence -eq 'Full') { exit 0 }
        exit 1
    }

    'selftest' {
        $bak = Find-BackupForVersion $null
        if (-not $bak) {
            Fail 'No pristine IDMan.exe.BAK was found.'
            exit 1
        }
        $bakVer = Get-IdmVersion $bak
        $bakBytes = [IO.File]::ReadAllBytes($bak)
        $plan = Get-PatchPlan $bakBytes
        Say ('  Using backup    : ' + $bak + '  (' + (Format-Version $bakVer) + ')')
        if ($plan.Missing.Count -gt 0 -or $plan.Bad.Count -gt 0) {
            Fail ('The backup build is not recognised: ' + (Format-Version $bakVer))
            foreach ($m in $plan.Missing) { Say ('        missing: ' + $m) 'Yellow' }
            foreach ($b in $plan.Bad) { Say ('        bad    : ' + $b) 'Yellow' }
            exit 1
        }

        $inputHash = Get-Sha256 $bakBytes
        $res = Invoke-PatchBytes -Bytes $bakBytes -Patches $plan.Entries
        $outHash = Get-Sha256 $res.Bytes
        $known = $script:KnownGood[$inputHash]
        $engineOk = $false
        if ($known) {
            $engineOk = ($outHash -eq $known.Patched)
            Say ('  reference       : pristine ' + $known.Label + ' -> expected ' + $known.Patched.Substring(0, 12) + '...')
        }
        else {
            $engineOk = $false
            Say '  reference       : no built-in reference for this build; comparing with the live file' 'Yellow'
        }

        $liveHash = $null
        $liveVer = $null
        if ($script:IDMExe -and (Test-Path -LiteralPath $script:IDMExe)) {
            $liveHash = (Get-FileHash -LiteralPath $script:IDMExe -Algorithm SHA256).Hash
            $liveVer = Get-IdmVersion $script:IDMExe
        }
        $liveMatches = ($liveHash -and $liveHash -eq $outHash)
        if ($liveMatches -and -not $known) { $engineOk = $true }

        Say ('  backup build    : ' + (Format-Version $bakVer) + '  (plan ' + $plan.Total + ' bytes)')
        Say ('  patches applied : ' + $res.Changed + ' (already ' + $res.Already + ', unexpected ' + $res.Unexpected + ')')
        Say ('  truncated       : ' + $res.Truncated + ' -> ' + $res.Bytes.Length + ' bytes')
        Say ('  computed sha256 : ' + $outHash)
        if ($liveHash) {
            Say ('  live IDMan.exe  : ' + $liveHash + '  (' + (Format-Version $liveVer) + ')' + $(if ($liveMatches) { '  [matches]' } else { '  [different build]' }))
        }
        Say ''

        # Safety test: a corrupted byte at a signature site must be refused.
        $refusalOk = $false
        $sample = $null
        foreach ($p in $plan.Entries) {
            if ($p.Site -notin @('checksum', 'certificate-table')) { $sample = $p; break }
        }
        if ($sample) {
            $copy = [byte[]]$bakBytes.Clone()
            $copy[$sample.Off] = [byte]0x00
            if ($copy[$sample.Off] -eq $sample.Orig -or $copy[$sample.Off] -eq $sample.New) {
                $copy[$sample.Off] = [byte]0xFF
            }
            $corruptPlan = Get-PatchPlan $copy
            $refusalOk = ($corruptPlan.Bad.Count -gt 0)
            Say ('  refusal test    : ' + $(if ($refusalOk) { 'corrupted byte correctly rejected' } else { 'FAILED - corrupted byte was accepted' }) + '  (' + $sample.Site + ')' ) $(if ($refusalOk) { 'Green' } else { 'Red' })
        }
        else {
            Say '  refusal test    : no signature site available to test' 'Yellow'
        }
        Say ''

        if ($engineOk -and $refusalOk) {
            Say '  SELFTEST PASSED - patch engine matches the known-good reference and refuses bad bytes.' 'Green'
            exit 0
        }
        Say '  SELFTEST FAILED.' 'Red'
        exit 1
    }

    'diag' {
        Say ('  Script          : v' + $script:Version)
        Say ('  PowerShell      : ' + $PSVersionTable.PSVersion.ToString() + '  (' + $PSVersionTable.PSEdition + ')')
        Say ('  OS              : ' + [Environment]::OSVersion.VersionString)
        Say ('  Administrator   : ' + (Test-Admin))
        Say ('  IDM folder      : ' + $(if ($script:IDMDir) { $script:IDMDir } else { '<not found>' }))
        Say ('  Registry backup : ' + $(if (Test-Path -LiteralPath $script:RegBackupFile) { $script:RegBackupFile } else { 'not saved' }))
        Say ''
        if ($script:IDMExe -and (Test-Path -LiteralPath $script:IDMExe)) {
            Write-PatchReport 'INSTALLED  IDMan.exe' $script:IDMExe
        }
        else {
            Say '  INSTALLED  IDMan.exe: not found' 'Yellow'
            Say ''
        }
        $backups = @(Get-IdmBackupFiles)
        if ($backups.Count -eq 0) {
            Say '  BACKUPS: none' 'DarkGray'
            Say ''
        }
        else {
            foreach ($b in $backups) { Write-PatchReport ('BACKUP     ' + $b.Name) $b.FullName }
        }

        if (-not $script:NoNetwork) {
            $latest = Get-LatestIdmRelease
            Say ('  Latest official : ' + $(if ($latest) { (Format-BuildLabel $latest.Version) + '  ' + $latest.Url } else { 'could not determine' })) 'DarkGray'
            Say ''
        }

        Say '  IDM-related services:'
        $svc = @()
        try { $svc = @(Get-Service -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'IDM|Download' -or $_.DisplayName -match 'IDM|Download' }) } catch { }
        if ($svc.Count -eq 0) { Say '    none' 'DarkGray' }
        else { foreach ($s in $svc) { Say ('    ' + $s.Status + '  ' + $s.Name + '  ' + $s.DisplayName) } }

        Say '  IDM-related scheduled tasks:'
        $tasks = @()
        try { $tasks = @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskName -match 'IDM|Download|Crack|Patch' -or $_.TaskPath -match 'IDM|Crack|Patch' }) } catch { }
        if ($tasks.Count -eq 0) { Say '    none' 'DarkGray' }
        else { foreach ($t in $tasks) { Say ('    ' + $t.State + '  ' + $t.TaskPath + $t.TaskName) } }

        Say '  IDM-related startup entries:'
        $startup = @()
        try { $startup = @(Get-CimInstance Win32_StartupCommand -ErrorAction SilentlyContinue | Where-Object { $_.Command -match 'IDM|Crack|Patch' -or $_.Name -match 'IDM|Crack|Patch' }) } catch { }
        if ($startup.Count -eq 0) { Say '    none' 'DarkGray' }
        else { foreach ($s in $startup) { Say ('    ' + $s.Name + '  ->  ' + $s.Command) } }

        Say '  IDM-related processes:'
        $procs = @()
        try { $procs = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match 'IDM|Download|Crack|Patch' }) } catch { }
        if ($procs.Count -eq 0) { Say '    none' 'DarkGray' }
        else { foreach ($p in $procs) { Say ('    ' + $p.Id + '  ' + $p.ProcessName) } }

        Say ''
        Say '  RESULT: copy this output to the developer.' 'Yellow'
        exit 0
    }

    'watch' {
        if (-not $script:IDMExe -or -not (Test-Path -LiteralPath $script:IDMExe)) {
            Fail 'Internet Download Manager was not found.'
            exit 1
        }
        Say ('  Watching IDMan.exe for ' + $Seconds + ' seconds.') 'Cyan'
        Say '  Start, close, or restart IDM now - every change is printed.' 'Gray'
        Say ''
        $lastStamp = [datetime]::MinValue
        $lastLen = -1
        for ($i = 0; $i -lt $Seconds; $i++) {
            $item = Get-Item -LiteralPath $script:IDMExe -ErrorAction SilentlyContinue
            if (-not $item) { Say '  IDMan.exe disappeared.' 'Red'; break }
            if ($item.LastWriteTime -ne $lastStamp -or $item.Length -ne $lastLen) {
                $b = [IO.File]::ReadAllBytes($script:IDMExe)
                $pe = Get-PeInfo $b
                $hash = Get-Sha256 $b
                $marker = if ($pe.Ok) { ('{0:X2} {1:X2}' -f $b[$pe.Checksum], $b[$pe.Checksum + 1]) } else { 'n/a' }
                $label = $null
                if ($script:KnownPatched.ContainsKey($hash)) { $label = 'known-good patched ' + $script:KnownPatched[$hash] }
                elseif ($script:KnownGood.ContainsKey($hash)) { $label = 'pristine ' + $script:KnownGood[$hash].Label }
                if (-not $label) {
                    $plan = Get-PatchPlan $b
                    if ($plan.Missing.Count -gt 0 -or $plan.Bad.Count -gt 0) {
                        $label = 'unknown layout'
                    }
                    else {
                        $done = @($plan.Entries | Where-Object { $b[$_.Off] -eq $_.New }).Count
                        $label = if ($done -eq $plan.Total) { 'patched (unknown reference)' }
                                 elseif ($done -eq 0) { 'pristine (signatures matched)' }
                                 else { "partially patched ($done/$($plan.Total))" }
                    }
                }
                Say ('  {0}  size={1}  marker={2}  sha={3}  ({4})  modified={5}' -f
                    (Get-Date -Format 'HH:mm:ss'), $b.Length, $marker, $hash.Substring(0, 12), $label,
                    $item.LastWriteTime.ToString('HH:mm:ss')) 'Yellow'
                $lastStamp = $item.LastWriteTime
                $lastLen = $item.Length
            }
            Start-Sleep -Seconds 1
        }
        Say ''
        Say '  Watch finished.' 'Gray'
        exit 0
    }

    'restore' {
        if (-not $script:IDMExe -or -not (Test-Path -LiteralPath $script:IDMExe)) {
            Fail 'Internet Download Manager was not found.'
            exit 1
        }
        $ver = Get-IdmVersion $script:IDMExe
        $target = Find-BackupForVersion $ver
        if (-not $target -and $Force) { $target = Find-AnyPristineBackup }
        if (-not $target) {
            Fail ('No pristine backup found for ' + (Format-Version $ver) + '.')
            Say '  Backups searched: ' 'Gray'
            foreach ($b in @(Get-IdmBackupFiles)) {
                Say ('    ' + $b.Name + '  (' + (Format-Version (Get-IdmVersion $b.FullName)) + ', signature ' + (Get-AuthenticodeSignature -LiteralPath $b.FullName).Status + ')') 'DarkGray'
            }
            Say '  Use -Force to restore a pristine backup of a different build.' 'Gray'
            exit 1
        }

        $targetVer = Get-IdmVersion $target
        if ($script:PreviewOnly) {
            Say ('  Preview: would restore ' + (Split-Path -Leaf $target) + ' (' + (Format-Version $targetVer) + ') over ' + (Format-Version $ver) + '.')
            if (Test-Path -LiteralPath $script:RegBackupFile) {
                Say '  Preview: would restore the saved pre-activation registry values.' 'Gray'
            }
            else {
                Say '  Preview: no saved registry backup; would remove idmvers/Serial and reset LstCheck.' 'Gray'
            }
            Say ''
            Say '  PREVIEW ONLY - nothing was changed.' 'Yellow'
            exit 0
        }
        Say '  Stopping IDM ...'
        Stop-Idm
        Say ('  Restoring ' + (Split-Path -Leaf $target) + ' (' + (Format-Version $targetVer) + ') ...')
        try {
            Restore-BinaryFromBackup $target
        }
        catch {
            Fail ('Could not restore the binary: ' + $_.Exception.Message)
            exit 1
        }
        Say '  Binary restored and verified.' 'Green'

        $regRestored = Restore-RegBackup
        if ($regRestored) {
            Say '  Registry values restored to their pre-activation state.' 'Green'
        }
        else {
            Say '  No saved registry backup was found.' 'Yellow'
            Remove-RegValue $script:HkcuIdm 'idmvers' | Out-Null
            Remove-RegValue $script:HkcuIdm 'Serial' | Out-Null
            Set-RegString $script:HkcuIdm 'LstCheck' (Get-InvariantDate) | Out-Null
            Say '  Removed idmvers/Serial and reset LstCheck; FName/Registered were left as-is.' 'Gray'
            Say '  No pre-activation snapshot existed (for example an activation by an older version).' 'DarkGray'
        }
        Say '  Restored. IDM is back to its original, unpatched state.' 'Green'
        Say '  Updates are active again; IDM may upgrade itself and undo patches.' 'DarkGray'
        exit 0
    }

    'preview' {
        $installed = Invoke-IdmPreflight
        if (-not $script:IDMExe -or -not (Test-Path -LiteralPath $script:IDMExe)) {
            Say '  Preview finished: IDM is not installed, so there is nothing to patch.' 'Yellow'
            exit 0
        }
        Write-PatchReport 'INSTALLED  IDMan.exe' $script:IDMExe
        Write-RegistryPreview

        $bytes = [IO.File]::ReadAllBytes($script:IDMExe)
        $plan = Get-PatchPlan $bytes
        $supported = ($plan.Missing.Count -eq 0 -and $plan.Bad.Count -eq 0)
        $backup = Find-BackupForVersion (Get-IdmVersion $script:IDMExe)
        Say ('  Backup          : ' + $(if ($backup) { 'already present' } else { 'would create a pristine backup of the current build' }))
        $regPlan = if (Test-Path -LiteralPath $script:RegBackupFile) {
            'already saved'
        }
        elseif (Test-ActivationState @(Get-RegSnapshot)) {
            'not possible: registry is already activated (originals unknown)'
        }
        else {
            'would save the current values for restore'
        }
        Say ('  Registry backup : ' + $regPlan)
        Say ('  Live check      : would launch IDM, read idmvers, and restore the backup on failure')
        Say ''
        Say '  PREVIEW ONLY - nothing was changed.' 'Yellow'
        if ($supported) { exit 0 }
        exit 2
    }

    'activate' {
        # 0. Make sure IDM is installed and offer an update if it is old ----
        $installed = Invoke-IdmPreflight
        if (-not $installed) { exit 0 }

        # 1. Detect the code layout ---------------------------------------
        Say '  [1/7] Detecting the patch sites ...'
        $ver = Get-IdmVersion $script:IDMExe
        $bytes = [IO.File]::ReadAllBytes($script:IDMExe)
        $plan = Get-PatchPlan $bytes
        $supported = ($plan.Missing.Count -eq 0 -and $plan.Bad.Count -eq 0)

        if ($supported) {
            Say ('        ' + (Format-Version $ver) + '  (signatures matched, ' + $plan.Total + ' bytes)') 'DarkGray'
        }
        else {
            Say ('        installed build : ' + (Format-Version $ver)) 'Yellow'
            Say '        patch signatures did not match this build:' 'Yellow'
            foreach ($m in $plan.Missing) { Say ('          missing: ' + $m) 'Yellow' }
            foreach ($b in $plan.Bad) { Say ('          bad    : ' + $b) 'Yellow' }
            Say ''

            # If another tool modified the live file, our own signed backup
            # is the trustworthy source. Only restore a backup of the same
            # build, so this never silently downgrades.
            $bakVer = if (Test-Path -LiteralPath $script:IDMBak) { Get-IdmVersion $script:IDMBak } else { $null }
            if ($bakVer -and $bakVer -eq $ver -and (Test-PristineBackup $script:IDMBak)) {
                Say '        installed file was modified by another tool.' 'Yellow'
                Say '        restoring the pristine, signed backup first ...' 'Yellow'
                try {
                    Stop-Idm
                    Restore-BinaryFromBackup $script:IDMBak
                    $bytes = [IO.File]::ReadAllBytes($script:IDMExe)
                    $plan = Get-PatchPlan $bytes
                    $supported = ($plan.Missing.Count -eq 0 -and $plan.Bad.Count -eq 0)
                    if ($supported) {
                        Say ('        restored: ' + $plan.Total + ' patch bytes recognised') 'DarkGray'
                    }
                }
                catch {
                    Say ('        backup restore failed: ' + $_.Exception.Message) 'Yellow'
                }
            }

            # Last resort: install a known-good build, unless -Force says not
            # to touch the installed version.
            if (-not $supported -and -not $Force -and -not $script:NoNetwork) {
                Say ''
                Say '        Installing a known-good 6.43 build ...' 'Yellow'
                try {
                    Install-KnownGoodIdm
                    $ver = Get-IdmVersion $script:IDMExe
                    $bytes = [IO.File]::ReadAllBytes($script:IDMExe)
                    $plan = Get-PatchPlan $bytes
                    $supported = ($plan.Missing.Count -eq 0 -and $plan.Bad.Count -eq 0)
                    if (-not $supported) { throw ('Installed build is still not recognised: ' + $ver) }
                    Say ('        installed: ' + (Format-Version $ver) + '  (' + $plan.Total + ' patch bytes)') 'DarkGray'
                }
                catch {
                    Fail ('Could not install a recognised build: ' + $_.Exception.Message)
                    Say '  Nothing was written to IDMan.exe.' 'Gray'
                    exit 1
                }
            }

            if (-not $supported) {
                Say ''
                Say '  This build''s code layout is not recognised.' 'Red'
                Say '  Refusing to patch: writing here could corrupt IDMan.exe.' 'Red'
                Say '  No files were changed. Run "diag" and send the output to add support.' 'Gray'
                exit 1
            }
        }
        Say ''

        # 2. Stop IDM ------------------------------------------------------
        Say '  [2/7] Closing Internet Download Manager ...'
        Stop-Idm
        Say '        done.' 'DarkGray'
        Say ''

        # 3. Backup --------------------------------------------------------
        Say '  [3/7] Checking backup ...'
        $bakVer = if (Test-Path -LiteralPath $script:IDMBak) { Get-IdmVersion $script:IDMBak } else { $null }
        if ($bakVer -and ($bakVer -ne $ver -or -not (Test-PristineBackup $script:IDMBak))) {
            if (Test-Path -LiteralPath $script:IDMBak) {
                Archive-OldBackup $bakVer
                Say ('        archived the old backup (' + (Format-Version $bakVer) + ')') 'DarkGray'
            }
            $bakVer = $null
        }
        if (-not $bakVer) {
            if (Backup-CurrentIdm) {
                Say ('        created a pristine backup for ' + (Format-Version $ver)) 'DarkGray'
            }
            else {
                Say '        no pristine backup for this build (installed file is modified).' 'Yellow'
                Say '        continuing without an automatic restore point.' 'Gray'
            }
        }
        else {
            Say '        backup already present.' 'DarkGray'
        }
        Say ''

        # 4. Patch binary --------------------------------------------------
        Say '  [4/7] Patching IDMan.exe ...'
        $bytes = [IO.File]::ReadAllBytes($script:IDMExe)
        $inputHash = Get-Sha256 $bytes
        $before = $bytes.Length
        $plan = Get-PatchPlan $bytes
        if ($plan.Missing.Count -gt 0 -or $plan.Bad.Count -gt 0) {
            Say '        the file changed while preparing the patch; re-run the activator.' 'Red'
            Say '        Nothing was written.' 'Gray'
            exit 1
        }

        $res = Invoke-PatchBytes -Bytes $bytes -Patches $plan.Entries

        if ($res.Changed -eq 0 -and -not $res.Truncated) {
            Say '        already patched - no changes needed.' 'DarkGray'
        }
        else {
            Write-BytesAtomic -Path $script:IDMExe -Bytes $res.Bytes
            Say ('        patched ' + $res.Changed + ' byte(s); size ' + $before + ' -> ' + $res.Bytes.Length)
        }

        $diskHash = (Get-FileHash -LiteralPath $script:IDMExe -Algorithm SHA256).Hash
        $expectedHash = Get-Sha256 $res.Bytes
        if ($diskHash -ne $expectedHash) {
            Fail 'The file on disk does not match the patched bytes.'
            exit 1
        }
        $known = $script:KnownGood[$inputHash]
        if ($known -and $diskHash -ne $known.Patched) {
            Say '        known-good hash mismatch after patching; restoring the backup ...' 'Red'
            try { Restore-BinaryFromBackup $script:IDMBak } catch { }
            Fail ('The engine produced an unexpected result for ' + $known.Label + '. Nothing was kept.')
            exit 1
        }
        if ($known) {
            Say ('        known-good hash matched (' + $known.Label + ')') 'DarkGray'
        }
        Say ''

        # 5. Registry ------------------------------------------------------
        Say '  [5/7] Applying registry registration ...'
        $regBackupState = Save-RegBackup
        if ($regBackupState -eq 'saved') {
            Say ('        saved the original registry values to ' + (Split-Path -Leaf $script:RegBackupFile)) 'DarkGray'
        }
        elseif ($regBackupState -eq 'exists') {
            Say '        using the registry backup saved by the first activation.' 'DarkGray'
        }
        elseif ($regBackupState -eq 'activated') {
            Say '        registry was already activated (for example by an older version).' 'DarkGray'
            Say '        The original values are unknown; restore will use the fallback.' 'DarkGray'
        }
        else {
            Say '        continuing without a registry restore point.' 'Yellow'
        }
        $user = if ($env:USERNAME) { $env:USERNAME } else { [Environment]::UserName }
        $null = Set-RegString $script:HkcuIdm 'FName' $user
        $null = Set-RegString $script:HkcuIdm 'LName' ''
        $null = Set-RegDword $script:HkcuIdm 'Registered' 1
        $null = Set-RegDword $script:HklmIdm 'AdvIntDriverEnabled2' 1

        # Let IDM recompute the version string from the patched binary.
        $null = Remove-RegValue $script:HkcuIdm 'idmvers'
        $null = Remove-RegValue $script:HkcuIdm 'Serial'

        # Best-effort hint only: push the recorded last-check date forward.
        $null = Set-RegString $script:HkcuIdm 'LstCheck' $script:FarFutureDate

        Say '        FName=<your Windows account>, LName=<empty>, Registered=1, AdvIntDriverEnabled2=1' 'DarkGray'
        Say ('        update-check hint set to ' + $script:FarFutureDate + ' (best effort, not a guarantee)') 'DarkGray'
        Say ''

        # 6. Verify --------------------------------------------------------
        Say '  [6/7] Verifying ...'
        $checks = New-Object System.Collections.ArrayList

        $disk = [IO.File]::ReadAllBytes($script:IDMExe)
        $diskPe = Get-PeInfo $disk
        $diskHash = Get-Sha256 $disk
        $diskEnd = if ($diskPe.Ok) { $diskPe.End } else { 0 }
        $verifyPlan = Get-PatchPlan $disk
        $planOk = ($verifyPlan.Missing.Count -eq 0 -and $verifyPlan.Bad.Count -eq 0)
        $goodBytes = 0
        if ($planOk) {
            foreach ($p in $verifyPlan.Entries) { if ($disk[$p.Off] -eq $p.New) { $goodBytes++ } }
        }
        $known = $script:KnownGood[$inputHash]
        $hashOk = if ($known) { $diskHash -eq $known.Patched } else { $true }
        $patchesOk = ($planOk -and $goodBytes -eq $verifyPlan.Total -and $verifyPlan.Total -ge $script:BaseSiteCount -and $hashOk)
        [void]$checks.Add(@{ Name = 'patch signatures matched'; Ok = $planOk; Detail = (Format-Version $ver) + ' (' + $verifyPlan.Total + ' bytes)' })
        [void]$checks.Add(@{ Name = 'binary patches applied'; Ok = $patchesOk; Detail = "$goodBytes/$($verifyPlan.Total)" + $(if ($known) { ', known-good hash' } else { '' }) })
        [void]$checks.Add(@{ Name = 'signature stripped (no tamper flag)'; Ok = ($diskPe.Ok -and $disk.Length -eq $diskEnd); Detail = "$($disk.Length) bytes" })
        [void]$checks.Add(@{ Name = 'FName matches your account'; Ok = ((Get-RegValue $script:HkcuIdm 'FName') -eq $user); Detail = (Mask-Name $user) })
        [void]$checks.Add(@{ Name = 'Registered = 1'; Ok = ((Get-RegValue $script:HkcuIdm 'Registered') -eq 1); Detail = "$(Get-RegValue $script:HkcuIdm 'Registered')" })
        [void]$checks.Add(@{ Name = 'AdvIntDriverEnabled2 = 1'; Ok = ((Get-RegValue $script:HklmIdm 'AdvIntDriverEnabled2') -eq 1); Detail = "$(Get-RegValue $script:HklmIdm 'AdvIntDriverEnabled2')" })

        # End-to-end: launch IDM, confirm it starts, close it gracefully so it
        # persists its licence state, then read the version string back.
        Say '        launching IDM for a live check ...' 'DarkGray'
        $idmProc = $null
        try { $idmProc = Start-Process -FilePath $script:IDMExe -PassThru -ErrorAction Stop }
        catch { Say '        (could not launch IDM for the live check)' 'Yellow' }

        $started = $false
        if ($idmProc) {
            for ($i = 0; $i -lt 40; $i++) {
                Start-Sleep -Milliseconds 500
                $idmProc.Refresh()
                if ($idmProc.HasExited) { break }
                if ($idmProc.MainWindowHandle -ne 0) { $started = $true; break }
            }
            if (-not $started -and -not $idmProc.HasExited) { $started = $true }
        }
        $startedDetail = if ($started) { 'running' } else { 'exited immediately' }
        [void]$checks.Add(@{ Name = 'IDM starts without complaining'; Ok = $started; Detail = $startedDetail })

        # IDM persists "idmvers" on a clean shutdown. Poll while it runs so a
        # slow first start or a modal dialog cannot turn a good patch into a
        # false failure.
        $licenceVer = $null
        if ($started) {
            try { [void]$idmProc.CloseMainWindow() } catch { }
            for ($i = 0; $i -lt 40; $i++) {
                Start-Sleep -Milliseconds 500
                $licenceVer = Get-RegValue $script:HkcuIdm 'idmvers'
                if ($licenceVer) { break }
                $idmProc.Refresh()
                if ($idmProc.HasExited) { break }
            }
        }
        Stop-Idm

        $isFull = ($licenceVer -and ($licenceVer -match 'Full') -and ($licenceVer -notmatch 'Trial'))
        [void]$checks.Add(@{ Name = 'IDM reports a full licence'; Ok = [bool]$isFull; Detail = "$licenceVer" })

        Say ''
        foreach ($c in $checks) {
            if ($c.Ok) { Say ('        [ OK ] ' + $c.Name + '  (' + $c.Detail + ')') 'Green' }
            else { Say ('        [FAIL] ' + $c.Name + '  (' + $c.Detail + ')') 'Red' }
        }
        Say ''

        # If the live licence check failed, do not leave a broken binary
        # behind: restore the pristine backup for this exact build.
        if (-not $isFull) {
            $restorePath = Find-BackupForVersion $ver
            if (-not $restorePath) { $restorePath = $script:IDMBak }
            if ($restorePath -and (Test-Path -LiteralPath $restorePath) -and
                ((Get-IdmVersion $restorePath) -eq $ver) -and (Test-PristineBackup $restorePath)) {
                Say '        restoring the pristine backup because the licence check failed ...' 'Yellow'
                Stop-Idm
                try { Restore-BinaryFromBackup $restorePath } catch { }
                Say '        restored; no changes were kept.' 'Yellow'
                Say ''
            }
        }

        # Integration components are a separate concern from the licence: if
        # they are missing IDM still runs registered, but it shows a
        # "cannot find N file(s)" dialog at startup. Warn, do not fail.
        $missingIntegration = Get-MissingIntegrationFiles
        if ($missingIntegration.Count -gt 0) {
            Say ('        [WARN] integration files missing (' + $missingIntegration.Count + '): ' + ($missingIntegration -join ', ')) 'Yellow'
            Say ('               IDM will show "cannot find ' + $missingIntegration.Count + ' file(s)" at startup.') 'Gray'
            Say '               Fix: run the official installer for this build with /skipdlgs,' 'Gray'
            Say '               then run this activator again. The licence is not affected.' 'Gray'
            Say ''
        }

        # 7. Start IDM -----------------------------------------------------
        Say '  [7/7] Starting Internet Download Manager ...'
        $launched = $false
        try {
            # Hand the launch to Explorer so IDM starts at normal integrity,
            # not elevated, even when this script runs as administrator.
            Start-Process -FilePath 'explorer.exe' `
                -ArgumentList ('"' + $script:IDMExe + '"') -ErrorAction Stop | Out-Null
        }
        catch { }

        for ($i = 0; $i -lt 14; $i++) {
            Start-Sleep -Milliseconds 500
            if (Get-Process -Name 'IDMan' -ErrorAction SilentlyContinue) { $launched = $true; break }
        }
        if (-not $launched) {
            try {
                Start-Process -FilePath $script:IDMExe -ErrorAction Stop | Out-Null
                $launched = $true
            }
            catch { }
        }

        if ($launched) {
            Say '        IDM is running.' 'DarkGray'
        }
        else {
            Say '        could not start IDM automatically - open it manually.' 'Yellow'
        }
        Say ''

        $failed = @($checks | Where-Object { -not $_.Ok })
        if ($failed.Count -eq 0) {
            Say '  ============================================================' 'Green'
            Say '   REGISTERED - IDM now has a full, permanent licence.' 'Green'
            Say '  ============================================================' 'Green'
            Say ''
            Say '   IDM is open now: Help -> About should say "Full".' 'Gray'
            Say '   If IDM updates to a newer build, run this activator again.' 'Yellow'
            Say '   The signature engine will try the new build; if it cannot' 'Gray'
            Say '   recognise the code layout it refuses without writing anything.' 'Gray'
            Say ''
            exit 0
        }

        Say '  ============================================================' 'Red'
        Say ('   NOT REGISTERED - ' + $failed.Count + ' check(s) failed.') 'Red'
        Say '  ============================================================' 'Red'
        Say ''
        Say '   Send the log file so the cause can be identified:' 'Gray'
        Say ('   ' + $LogFile) 'Gray'
        Say ''
        exit 1
    }
}
}
catch {
    Fail ('Unexpected error: ' + $_.Exception.Message)
    Say ('  ' + $_.ScriptStackTrace) 'DarkGray'
    exit 1
}
