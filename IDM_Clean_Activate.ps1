<#
    IDM Clean Activate v3.10.0
    ---------------------------------------------------------------------------
    Registers Internet Download Manager for life using ONLY the documented
    binary patch set + registry values. No third-party crack executable.

    Modes:
      activate  (default)  Patch IDMan.exe, apply registry, verify.
      status               Show current state (no admin needed).
      restore              Put the original IDMan.exe.BAK back.
      selftest             Prove the patch engine reproduces the known-good file.
      help                 Show usage.
#>
[CmdletBinding()]
param(
    [ValidateSet('activate', 'status', 'restore', 'selftest', 'diag', 'watch', 'help')]
    [string]$Mode = 'activate',
    [switch]$Elevated,
    [switch]$Force
)

$ErrorActionPreference = 'Continue'

# --------------------------------------------------------------------------
# Logging
# --------------------------------------------------------------------------
$WorkDir = Join-Path $env:LOCALAPPDATA 'IDM_Clean'
if (-not (Test-Path $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir -Force | Out-Null }
$LogFile = Join-Path $WorkDir 'activate.log'

function Say {
    param([string]$Text = '', [string]$Color = 'Gray')
    Write-Host $Text -ForegroundColor $Color
    try { Add-Content -Path $LogFile -Value $Text -Encoding UTF8 -ErrorAction SilentlyContinue } catch { }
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
$script:Candidates = @()
if (${env:ProgramFiles(x86)}) { $script:Candidates += (Join-Path ${env:ProgramFiles(x86)} 'Internet Download Manager') }
if ($env:ProgramFiles) { $script:Candidates += (Join-Path $env:ProgramFiles 'Internet Download Manager') }

function Find-Idm {
    foreach ($candidate in $script:Candidates) {
        if (Test-Path (Join-Path $candidate 'IDMan.exe')) {
            $script:IDMDir = $candidate
            $script:IDMExe = Join-Path $candidate 'IDMan.exe'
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

# Files IDM needs for browser/system integration. If any is missing, IDM shows
#   "IDM cannot find N file(s) that are necessary for browser and system
#    integration. Please reinstall IDM"
# at startup. This exact list was derived by diffing the official installer's
# own log (IDMSetup2.log) against the files actually present on disk after a
# repair was needed. They are checked but are NOT a success criterion for the
# licence: a missing component does not unregister IDM, it only breaks
# integration. A normal IDM install always has them.
$script:IntegrationFiles = @('IDMShellExt64.dll', 'IDMMsgHost.exe', 'Uninstall.exe')

$script:HkcuIdm = 'HKCU:\Software\DownloadManager'
$script:HklmIdm = 'HKLM:\SOFTWARE\Wow6432Node\Internet Download Manager'

# The patch offsets below are specific to one IDM build. Patching any other
# build would corrupt IDMan.exe, so activation refuses to run on a mismatch.
$script:SupportedVersion = '6.43.19'
$script:SupportedBuild   = '19'

# IDM re-checks for updates every 2 weeks. There is no documented switch to
# disable it, so the only practical defence is to notice when the file has been
# replaced and tell the user to re-run. `LstCheck` is pushed into the future as
# a best-effort hint; it is deliberately NOT counted as a success criterion
# because its effect could not be verified.
$script:FarFutureDate = '12/31/99'

# The official download page now ships 6.43 build 20, which this patch table
# does not support. These are pinned Internet Archive copies of the genuine,
# Tonec-signed 6.43 build 19 installer (byte-identical to the local one used
# to derive the patch table). SHA-256 and Authenticode are verified before it
# is executed, so a tampered or substituted download is rejected.
$script:InstallerSha256 = 'AB577063D4D157CACF126D38DB237886493E5888A3E1E259DFB72E95B297376B'
$script:InstallerUrls = @(
    'https://web.archive.org/web/20261130233127id_/https://download.internetdownloadmanager.com/idman643build19.exe',
    'https://web.archive.org/web/20261128162517id_/https://download.internetdownloadmanager.com/idman643build19.exe'
)
$script:InstallerFile = Join-Path $WorkDir 'idman643build19.exe'

# offset -> @(original, patched). Ground truth extracted by byte-diffing the
# pristine IDMan.exe.BAK against the known-good registered IDMan.exe.
$script:Patches = @(
    # 0x158/0x159 are the low word of the PE optional-header CheckSum field.
    # The original crack normalises it to 87 E5; IDM does not verify it (the
    # known-good file's value does not match a real checksum recomputation).
    # Revision 3 (6,43,19,3) ships E2 8E there instead of 5B FE.
    @{ Off = 0x000158; Orig = 0x5B; New = 0x87; Alt = @(0xE2) },
    @{ Off = 0x000159; Orig = 0xFE; New = 0xE5; Alt = @(0x8E) },
    @{ Off = 0x000199; Orig = 0x9A; New = 0x00 },
    @{ Off = 0x00019A; Orig = 0x66; New = 0x00 },
    @{ Off = 0x00019C; Orig = 0x70; New = 0x00 },
    @{ Off = 0x00019D; Orig = 0x29; New = 0x00 },
    @{ Off = 0x0002D53D; Orig = 0x85; New = 0x33 },
    @{ Off = 0x0004C4F0; Orig = 0x83; New = 0xB8 },
    @{ Off = 0x0004C4F1; Orig = 0xE0; New = 0xFF },
    @{ Off = 0x0004C4F2; Orig = 0x0F; New = 0xFF },
    @{ Off = 0x0004C4F3; Orig = 0x83; New = 0xFF },
    @{ Off = 0x0004C4F4; Orig = 0xC0; New = 0x7F },
    @{ Off = 0x0004C4F5; Orig = 0x0F; New = 0x90 },
    @{ Off = 0x000545B8; Orig = 0x74; New = 0xEB },
    @{ Off = 0x00074C20; Orig = 0x6A; New = 0xC3 },
    @{ Off = 0x000756C0; Orig = 0x6A; New = 0xC3 },
    @{ Off = 0x0007B9D0; Orig = 0x6A; New = 0xC3 },
    @{ Off = 0x0007C820; Orig = 0x6A; New = 0xC3 },
    @{ Off = 0x00083440; Orig = 0x6A; New = 0xC3 },
    @{ Off = 0x00084240; Orig = 0x55; New = 0xC3 },
    @{ Off = 0x0009184C; Orig = 0x0F; New = 0x90 },
    @{ Off = 0x0009184D; Orig = 0x85; New = 0xE9 },
    # Skips the "The main IDM executive file is damaged" nag that IDM shows
    # ~15 s into a download when the licence check fails. The gate is
    #   cmp dword ptr [0x805840], 0 / je skip / call show-nag
    # so turning the conditional jump into an unconditional one jumps over
    # the nag and straight into the normal download-start path.
    @{ Off = 0x0009ACCF; Orig = 0x74; New = 0xEB },
    @{ Off = 0x000F813E; Orig = 0x74; New = 0xEB },
    @{ Off = 0x00132AD0; Orig = 0x6A; New = 0xC3 },
    @{ Off = 0x003F6724; Orig = 0x01; New = 0x00 },
    @{ Off = 0x003F6728; Orig = 0x1E; New = 0xFF },
    @{ Off = 0x003F6729; Orig = 0x00; New = 0xFF },
    @{ Off = 0x003F672A; Orig = 0x00; New = 0xFF },
    @{ Off = 0x003F672B; Orig = 0x00; New = 0x7F }
)

# --------------------------------------------------------------------------
# Helpers
# --------------------------------------------------------------------------
function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-EndOfSections {
    param([byte[]]$Bytes)
    $peOff = [BitConverter]::ToInt32($Bytes, 0x3C)
    $numSec = [BitConverter]::ToUInt16($Bytes, $peOff + 6)
    $optSize = [BitConverter]::ToUInt16($Bytes, $peOff + 20)
    $secOff = $peOff + 24 + $optSize
    $end = 0
    for ($i = 0; $i -lt $numSec; $i++) {
        $o = $secOff + ($i * 40)
        $e = [int64][BitConverter]::ToUInt32($Bytes, $o + 20) +
             [int64][BitConverter]::ToUInt32($Bytes, $o + 16)
        if ($e -gt $end) { $end = $e }
    }
    return [int]$end
}

function Get-Sha256 {
    param([byte[]]$Bytes)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash($Bytes))).Replace('-', '') }
    finally { $sha.Dispose() }
}

function Stop-Idm {
    foreach ($name in @('IDMan', 'IDMBroker')) {
        Get-Process -Name $name -ErrorAction SilentlyContinue |
            Stop-Process -Force -ErrorAction SilentlyContinue
    }
    Start-Sleep -Milliseconds 600
}

function Set-RegString {
    param([string]$Path, [string]$Name, [string]$Value)
    try {
        if (-not (Test-Path $Path)) { New-Item -Path $Path -Force -ErrorAction Stop | Out-Null }
        New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType String -Force -ErrorAction Stop | Out-Null
    }
    catch { Say ('        warning: could not write ' + $Path + '\' + $Name) 'Yellow' }
}

function Set-RegDword {
    param([string]$Path, [string]$Name, [int]$Value)
    try {
        if (-not (Test-Path $Path)) { New-Item -Path $Path -Force -ErrorAction Stop | Out-Null }
        New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType DWord -Force -ErrorAction Stop | Out-Null
    }
    catch { Say ('        warning: could not write ' + $Path + '\' + $Name) 'Yellow' }
}

function Get-RegValue {
    param([string]$Path, [string]$Name)
    if (-not (Test-Path $Path)) { return $null }
    $p = Get-ItemProperty -Path $Path -Name $Name -ErrorAction SilentlyContinue
    if ($null -eq $p) { return $null }
    return $p.$Name
}

# Never print or log a real account name. Show a masked form instead, so logs
# and screenshots shared for support do not expose the user's identity.
function Mask-Name {
    param([string]$Name)
    if (-not $Name) { return '<not set>' }
    if ($Name.Length -le 2) { return ('*' * $Name.Length) }
    return ($Name.Substring(0, 1) + ('*' * ($Name.Length - 2)) + $Name.Substring($Name.Length - 1))
}

# Returns $true when $Value is a known original (or already-patched) byte for
# this site. Some sites have build-specific original bytes (Alt).
function Test-PatchByte {
    param($Patch, [byte]$Value)
    if ($Value -eq $Patch.Orig -or $Value -eq $Patch.New) { return $true }
    $alt = $Patch['Alt']
    if ($alt -and ($alt -contains $Value)) { return $true }
    return $false
}

# Applies the patch table + strips the Authenticode certificate table.
# Returns a small report object.
function Invoke-PatchBytes {
    param([byte[]]$Bytes)

    $already = 0; $changed = 0; $unexpected = 0
    foreach ($p in $script:Patches) {
        $cur = $Bytes[$p.Off]
        if ($cur -eq $p.New) { $already++; continue }
        if (-not (Test-PatchByte $p $cur)) { $unexpected++ }
        $Bytes[$p.Off] = [byte]$p.New
        $changed++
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

function Write-BytesToFile {
    param([string]$Path, [byte[]]$Bytes)
    $item = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
    if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReadOnly)) {
        $item.Attributes = $item.Attributes -bxor [IO.FileAttributes]::ReadOnly
    }
    $fs = [IO.File]::Open($Path, [IO.FileMode]::Create, [IO.FileAccess]::Write, [IO.FileShare]::None)
    try {
        $fs.Write($Bytes, 0, $Bytes.Length)
        $fs.Flush($true)
    }
    finally { $fs.Dispose() }
}

function Get-IdmVersion {
    param([string]$Path)
    try { return (Get-Item -LiteralPath $Path).VersionInfo.FileVersion }
    catch { return $null }
}

# Returns $true when the on-disk build matches the one these offsets target.
function Test-SupportedVersion {
    param([string]$VersionString)
    if (-not $VersionString) { return $false }
    return ($VersionString -match '^\s*6,\s*43,\s*19(,\s*\d+)?\s*$')
}

# Downloads, verifies and silently installs the supported 6.43 build 19.
# Used when IDM is missing or an older/unsupported build is installed.
function Install-Idm {
    Say '  Downloading the supported IDM 6.43 build 19 installer ...' 'Yellow'
    Say ('  Target : ' + $script:InstallerFile) 'DarkGray'

    $ok = $false
    foreach ($url in $script:InstallerUrls) {
        try {
            Say ('  Source : ' + $url) 'DarkGray'
            Invoke-WebRequest -Uri $url -OutFile $script:InstallerFile -UseBasicParsing -TimeoutSec 600
            $hash = (Get-FileHash -LiteralPath $script:InstallerFile -Algorithm SHA256).Hash
            if ($hash -eq $script:InstallerSha256) { $ok = $true; break }
            Say ('  hash mismatch from this mirror, trying next ...') 'Yellow'
        }
        catch {
            Say ('  download failed: ' + $_.Exception.Message) 'Yellow'
        }
    }
    if (-not $ok) {
        throw 'Could not download a verified installer from any mirror.'
    }

    $sig = Get-AuthenticodeSignature -LiteralPath $script:InstallerFile
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notlike '*Tonec Inc.*') {
        throw ('Installer signature check failed: ' + $sig.Status)
    }
    Say '  Installer verified (Tonec signature + SHA-256).' 'Green'

    Say '  Running the installer silently (/skipdlgs) ...' 'Gray'
    $p = Start-Process -FilePath $script:InstallerFile -ArgumentList '/skipdlgs' -Wait -PassThru
    Say ('  installer exit code: ' + $p.ExitCode) 'DarkGray'

    for ($i = 0; $i -lt 30; $i++) {
        if (Find-Idm) { break }
        Start-Sleep -Seconds 1
    }
    if (-not $script:IDMExe) {
        throw 'IDM was not found after the installer finished.'
    }
}

# Returns the integration files that are absent from the install folder.
# An empty array means IDM has everything it needs.
function Get-MissingIntegrationFiles {
    $missing = @()
    if (-not $script:IDMDir) { return $missing }
    foreach ($f in $script:IntegrationFiles) {
        if (-not (Test-Path (Join-Path $script:IDMDir $f))) { $missing += $f }
    }
    return $missing
}

# Counts how many patch sites still hold a byte we recognise (original or
# already-patched). Anything less means this is a different build.
function Measure-PatchSites {
    param([byte[]]$Bytes)
    $recognised = 0
    foreach ($p in $script:Patches) {
        if (Test-PatchByte $p $Bytes[$p.Off]) { $recognised++ }
    }
    return $recognised
}

# True when the backup is a pristine, signed IDM build this table understands.
# A file patched by any tool loses its Authenticode signature, so Valid +
# all sites recognised is a strong "safe to restore" signal.
function Test-PristineBackup {
    param([string]$Path)
    if (-not $Path -or -not (Test-Path $Path)) { return $false }
    if (-not (Test-SupportedVersion (Get-IdmVersion $Path))) { return $false }
    if ((Get-AuthenticodeSignature -LiteralPath $Path).Status -ne 'Valid') { return $false }
    $bytes = [IO.File]::ReadAllBytes($Path)
    return ((Measure-PatchSites $bytes) -eq $script:Patches.Count)
}

# Prints a full, copy-pasteable report for one IDMan.exe file.
function Write-PatchReport {
    param([string]$Label, [string]$Path)
    if (-not $Path -or -not (Test-Path $Path)) {
        Say ('  ' + $Label + ': not present') 'DarkGray'
        return
    }
    $bytes = [IO.File]::ReadAllBytes($Path)
    $end = Get-EndOfSections $bytes
    $ver = Get-IdmVersion $Path
    $sig = (Get-AuthenticodeSignature -LiteralPath $Path).Status

    Say ('  ' + $Label)
    Say ('    path        : ' + $Path)
    Say ('    version     : ' + $ver)
    Say ('    size        : ' + $bytes.Length + ' bytes (image end ' + $end + ')')
    Say ('    modified    : ' + (Get-Item -LiteralPath $Path).LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'))
    Say ('    SHA-256     : ' + (Get-Sha256 $bytes))
    Say ('    signature   : ' + $sig)
    if ($bytes.Length -gt 0x159) {
        Say ('    marker      : 0x158=' + $bytes[0x158].ToString('X2') + '  0x159=' + $bytes[0x159].ToString('X2'))
    }

    $origCount = 0; $newCount = 0; $mismatches = @()
    foreach ($p in $script:Patches) {
        $cur = $bytes[$p.Off]
        if ($cur -eq $p.New) { $newCount++ }
        elseif (Test-PatchByte $p $cur) { $origCount++ }
        else { $mismatches += [pscustomobject]@{ Off = $p.Off; Orig = $p.Orig; New = $p.New; Actual = $cur } }
    }
    Say ('    patch sites : ' + ($origCount + $newCount) + ' / ' + $script:Patches.Count + ' recognised (original ' + $origCount + ', already patched ' + $newCount + ', unknown ' + $mismatches.Count + ')')
    foreach ($m in $mismatches) {
        Say ('    MISMATCH 0x{0:X6}  expected 0x{1:X2} or 0x{2:X2}, found 0x{3:X2}' -f $m.Off, $m.Orig, $m.New, $m.Actual) 'Yellow'
        $lo = [Math]::Max(0, $m.Off - 8)
        $hi = [Math]::Min($bytes.Length - 1, $m.Off + 8)
        Say ('      context : ' + (($bytes[$lo..$hi] | ForEach-Object { $_.ToString('X2') }) -join ' ')) 'DarkGray'
    }
    Say ''
}

# --------------------------------------------------------------------------
# Elevation
# --------------------------------------------------------------------------
$NeedsAdmin = $Mode -in @('activate', 'restore')

if ($NeedsAdmin -and -not (Test-Admin) -and -not $Elevated) {
    Say 'Requesting administrator rights (UAC prompt)...' 'Yellow'
    try {
        Remove-Item $LogFile -ErrorAction SilentlyContinue
        $argList = @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass',
            '-File', ('"' + $PSCommandPath + '"'),
            '-Mode', $Mode, '-Elevated'
        )
        if ($Force) { $argList += '-Force' }
        $proc = Start-Process -FilePath 'powershell.exe' -ArgumentList $argList `
            -Verb RunAs -Wait -PassThru -ErrorAction Stop
        if (Test-Path $LogFile) {
            Say ''
            Get-Content -LiteralPath $LogFile | ForEach-Object { Write-Host $_ }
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
if ($Mode -ne 'status') {
    Say ''
    Say '  ============================================================' 'Cyan'
    Say '   IDM Clean Activate v3.10.0' 'Cyan'
    Say '  ============================================================' 'Cyan'
    Say ''
}

# --------------------------------------------------------------------------
# Modes
# --------------------------------------------------------------------------
switch ($Mode) {

    'help' {
        Say 'Usage: IDM_Clean_Activate.cmd [-Mode activate|status|restore|selftest|diag|watch] [-Force]' 'White'
        Say ''
        Say '  activate   Install IDM if needed, patch, register, verify (default)' 'Gray'
        Say '  status     Show current registration state' 'Gray'
        Say '  restore    Restore IDMan.exe from IDMan.exe.BAK and re-enable updates' 'Gray'
        Say '  selftest   Check the patch engine against the known-good binary' 'Gray'
        Say '  diag       Show which patch sites differ on this IDM build' 'Gray'
        Say '  watch      Watch IDMan.exe for 2 minutes and report changes' 'Gray'
        Say ''
        Say '  -Force     Patch even if the IDM build is not the supported one' 'Yellow'
        Say '             (only if you know the offsets still apply)' 'DarkGray'
        exit 0
    }

    'status' {
        if (-not $script:IDMExe -or -not (Test-Path $script:IDMExe)) {
            Fail 'Internet Download Manager was not found.'
            exit 1
        }
        $bytes = [IO.File]::ReadAllBytes($script:IDMExe)
        $end = Get-EndOfSections $bytes
        $patched = 0
        foreach ($p in $script:Patches) { if ($bytes[$p.Off] -eq $p.New) { $patched++ } }
        $sig = (Get-AuthenticodeSignature -LiteralPath $script:IDMExe).Status
        $ver = Get-IdmVersion $script:IDMExe
        $supported = Test-SupportedVersion $ver
        $lstCheck = Get-RegValue $script:HkcuIdm 'LstCheck'

        Say ('  IDM folder      : ' + $script:IDMDir)
        Say ('  IDMan.exe build : ' + $ver + $(if ($supported) { '  (supported)' } else { '  (NOT supported)' }))
        Say ('  IDMan.exe size  : ' + $bytes.Length + ' bytes (image end ' + $end + ')')
        Say ('  Patched bytes   : ' + $patched + ' / ' + $script:Patches.Count)
        Say ('  Signature       : ' + $sig)
        Say ('  FName           : ' + (Mask-Name (Get-RegValue $script:HkcuIdm 'FName')) + '  (your Windows account)')
        Say ('  LName           : ' + (Get-RegValue $script:HkcuIdm 'LName'))
        Say ('  Registered      : ' + (Get-RegValue $script:HkcuIdm 'Registered'))
        Say ('  idmvers         : ' + (Get-RegValue $script:HkcuIdm 'idmvers'))
        Say ('  AdvIntDriver    : ' + (Get-RegValue $script:HklmIdm 'AdvIntDriverEnabled2'))
        Say ('  Update check    : last recorded ' + $lstCheck + ' (best-effort hint only)')
        $missingIntegration = Get-MissingIntegrationFiles
        if ($missingIntegration.Count -eq 0) {
            Say ('  Integration     : OK (' + $script:IntegrationFiles.Count + '/' + $script:IntegrationFiles.Count + ' required files present)') 'DarkGray'
        }
        else {
            Say ('  Integration     : MISSING ' + $missingIntegration.Count + ' - ' + ($missingIntegration -join ', ')) 'Yellow'
        }
        Say ''
        if ($patched -eq $script:Patches.Count -and $bytes.Length -eq $end) {
            Say '  VERDICT: binary is patched. Start IDM and check Help -> About.' 'Green'
        }
        elseif (-not $supported) {
            Say '  VERDICT: this IDM build is not supported by the patch set.' 'Red'
            Say '           Run "restore" then update the patch table for your build.' 'Gray'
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
        exit 0
    }

    'selftest' {
        if (-not $script:IDMBak -or -not (Test-Path $script:IDMBak)) {
            Fail 'IDMan.exe.BAK (pristine reference) not found.'
            exit 1
        }
        if (-not (Test-Path $script:IDMExe)) { Fail 'IDMan.exe not found.'; exit 1 }

        Say '  Applying patch engine to IDMan.exe.BAK ...'
        $bak = [IO.File]::ReadAllBytes($script:IDMBak)
        $res = Invoke-PatchBytes -Bytes $bak
        $mine = Get-Sha256 $res.Bytes
        $live = Get-Sha256 ([IO.File]::ReadAllBytes($script:IDMExe))

        Say ('  patches applied : ' + $res.Changed + ' (already ' + $res.Already + ', unexpected ' + $res.Unexpected + ')')
        Say ('  truncated       : ' + $res.Truncated + ' -> ' + $res.Bytes.Length + ' bytes')
        Say ('  computed sha256 : ' + $mine)
        Say ('  live IDMan.exe  : ' + $live)
        Say ''
        if ($mine -eq $live) {
            Say '  SELFTEST PASSED - patch engine is byte-identical to the known-good file.' 'Green'
            exit 0
        }
        Say '  SELFTEST: hashes differ (expected if IDM version changed).' 'Yellow'
        exit 1
    }

    'diag' {
        if (-not $script:IDMExe -or -not (Test-Path $script:IDMExe)) {
            Fail 'Internet Download Manager was not found.'
            exit 1
        }
        Write-PatchReport 'INSTALLED  IDMan.exe' $script:IDMExe
        Write-PatchReport 'BACKUP     IDMan.exe.BAK' $script:IDMBak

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
        if (-not $script:IDMExe -or -not (Test-Path $script:IDMExe)) {
            Fail 'Internet Download Manager was not found.'
            exit 1
        }
        Say '  Watching IDMan.exe for 120 seconds.' 'Cyan'
        Say '  Start, close, or restart IDM now - every change is printed.' 'Gray'
        Say ''
        $lastStamp = [datetime]::MinValue
        $lastLen = -1
        for ($i = 0; $i -lt 120; $i++) {
            $item = Get-Item -LiteralPath $script:IDMExe -ErrorAction SilentlyContinue
            if (-not $item) { Say '  IDMan.exe disappeared.' 'Red'; break }
            if ($item.LastWriteTime -ne $lastStamp -or $item.Length -ne $lastLen) {
                $b = [IO.File]::ReadAllBytes($script:IDMExe)
                $marker = ('{0:X2} {1:X2}' -f $b[0x158], $b[0x159])
                $label = switch ($marker) {
                    '87 E5' { 'our patch' }
                    '33 B7' { 'other tool' }
                    'E2 8E' { 'pristine 19.3' }
                    '5B FE' { 'pristine 19.2' }
                    default { 'unknown' }
                }
                Say ('  {0}  size={1}  marker={2} ({3})  modified={4}' -f (Get-Date -Format 'HH:mm:ss'), $b.Length, $marker, $label, $item.LastWriteTime.ToString('HH:mm:ss')) 'Yellow'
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
        if (-not $script:IDMBak -or -not (Test-Path $script:IDMBak)) {
            Fail 'IDMan.exe.BAK not found - nothing to restore from.'
            exit 1
        }
        Say '  Stopping IDM ...'
        Stop-Idm
        Say '  Restoring original IDMan.exe ...'
        Copy-Item -LiteralPath $script:IDMBak -Destination $script:IDMExe -Force
        Say '  Re-enabling the automatic update check ...'
        Set-RegString $script:HkcuIdm 'LstCheck' (Get-Date -Format 'MM/dd/yy')
        Say '  Restored. IDM is back to its original, unpatched state.' 'Green'
        Say '  Updates are active again; IDM may upgrade itself and undo patches.' 'DarkGray'
        exit 0
    }

    'activate' {
        # 0. Install IDM if it is missing -----------------------------------
        if (-not $script:IDMExe -or -not (Test-Path $script:IDMExe)) {
            Say '  [0/7] Internet Download Manager not found.' 'Yellow'
            Say '        Installing the supported build first ...' 'Yellow'
            try {
                Install-Idm
                Say ('        installed: ' + $script:IDMExe) 'DarkGray'
            }
            catch {
                Fail ('Could not install IDM: ' + $_.Exception.Message)
                exit 1
            }
            Say ''
        }

        # 1. Version check -------------------------------------------------
        Say '  [1/7] Checking IDM version ...'
        $ver = Get-IdmVersion $script:IDMExe
        $supported = Test-SupportedVersion $ver
        if (-not $supported) {
            Say ('        installed build : ' + $ver) 'Yellow'
            Say  '        supported build : 6.43.19 (build 19)' 'Yellow'
            if (-not $Force) {
                Say ''
                Say '  This activator only patches IDM 6.43 build 19.' 'Red'
                Say '  Installing the supported build now ...' 'Yellow'
                try {
                    Install-Idm
                    $ver = Get-IdmVersion $script:IDMExe
                    $supported = Test-SupportedVersion $ver
                    if (-not $supported) {
                        throw ('Installed build is still ' + $ver)
                    }
                    Say ('        installed: ' + $ver) 'DarkGray'
                }
                catch {
                    Fail ('Could not install the supported build: ' + $_.Exception.Message)
                    exit 1
                }
            }
            else {
                Say '        -Force given, continuing anyway.' 'Yellow'
            }
        }
        else {
            Say ('        ' + $ver + '  (supported)') 'DarkGray'
        }
        Say ''

        # 2. Stop IDM ------------------------------------------------------
        Say '  [2/7] Closing Internet Download Manager ...'
        Stop-Idm
        Say '        done.' 'DarkGray'
        Say ''

        # 3. Backup --------------------------------------------------------
        Say '  [3/7] Checking backup ...'
        if (-not (Test-Path $script:IDMBak)) {
            Copy-Item -LiteralPath $script:IDMExe -Destination $script:IDMBak -Force
            Say ('        created ' + $script:IDMBak) 'DarkGray'
        }
        else {
            Say '        backup already present.' 'DarkGray'
        }
        Say ''

        # 4. Patch binary --------------------------------------------------
        Say '  [4/7] Patching IDMan.exe ...'
        $bytes = [IO.File]::ReadAllBytes($script:IDMExe)
        $before = $bytes.Length

        # Safety net: every patch site must hold a byte we recognise.
        $recognised = Measure-PatchSites $bytes
        if ($recognised -lt $script:Patches.Count -and -not $Force) {
            # If another tool already patched the installed file, the signed
            # backup is the trustworthy source. Restore it automatically when
            # it is pristine (Valid signature + every site recognised).
            if (Test-PristineBackup $script:IDMBak) {
                Say '        installed file was modified by another tool.' 'Yellow'
                Say '        restoring the pristine, signed backup first ...' 'Yellow'
                Copy-Item -LiteralPath $script:IDMBak -Destination $script:IDMExe -Force
                $bytes = [IO.File]::ReadAllBytes($script:IDMExe)
                $before = $bytes.Length
                $recognised = Measure-PatchSites $bytes
                Say ('        restored: ' + $recognised + '/' + $script:Patches.Count + ' sites recognised') 'DarkGray'
            }
        }
        if ($recognised -lt $script:Patches.Count -and -not $Force) {
            Say ('        only ' + $recognised + '/' + $script:Patches.Count + ' patch sites match this build') 'Red'
            foreach ($p in $script:Patches) {
                $cur = $bytes[$p.Off]
                if (-not (Test-PatchByte $p $cur)) {
                    Say ('        differs at 0x{0:X6}: expected 0x{1:X2} or 0x{2:X2}, found 0x{3:X2}' -f $p.Off, $p.Orig, $p.New, $cur) 'Yellow'
                }
            }
            Say '        refusing to patch - this is not the expected IDM build.' 'Red'
            Say '        Run "diag" and send the output to add support for this build.' 'Gray'
            exit 1
        }

        $res = Invoke-PatchBytes -Bytes $bytes

        if ($res.Changed -eq 0 -and -not $res.Truncated) {
            Say '        already patched - no changes needed.' 'DarkGray'
        }
        else {
            Write-BytesToFile -Path $script:IDMExe -Bytes $res.Bytes
            Say ('        patched ' + $res.Changed + ' byte(s); size ' + $before + ' -> ' + $res.Bytes.Length)
        }
        if ($res.Unexpected -gt 0) {
            Say ('        note: ' + $res.Unexpected + ' byte(s) did not match the expected original') 'Yellow'
        }
        Say ''

        # 5. Registry ------------------------------------------------------
        Say '  [5/7] Applying registry registration ...'
        $user = $env:USERNAME
        Set-RegString $script:HkcuIdm 'FName' $user
        Set-RegString $script:HkcuIdm 'LName' ''
        Set-RegDword  $script:HkcuIdm 'Registered' 1
        Set-RegDword  $script:HklmIdm 'AdvIntDriverEnabled2' 1

        # Let IDM recompute the version string from the patched binary.
        foreach ($stale in @('idmvers', 'Serial')) {
            try {
                if (Test-Path $script:HkcuIdm) {
                    Remove-ItemProperty -Path $script:HkcuIdm -Name $stale -ErrorAction SilentlyContinue
                }
            } catch { }
        }

        # Best-effort hint only: push the recorded last-check date forward.
        # IDM has no documented switch to disable updates, and its effect could
        # not be verified, so this is NOT treated as a success criterion.
        Set-RegString $script:HkcuIdm 'LstCheck' $script:FarFutureDate

        Say '        FName=<your Windows account>, LName=<empty>, Registered=1, AdvIntDriverEnabled2=1' 'DarkGray'
        Say ('        update-check hint set to ' + $script:FarFutureDate + ' (best effort, not a guarantee)') 'DarkGray'
        Say ''

        # 6. Verify --------------------------------------------------------
        Say '  [6/7] Verifying ...'
        $checks = New-Object System.Collections.ArrayList

        $disk = [IO.File]::ReadAllBytes($script:IDMExe)
        $diskEnd = Get-EndOfSections $disk
        $goodBytes = 0
        foreach ($p in $script:Patches) { if ($disk[$p.Off] -eq $p.New) { $goodBytes++ } }
        [void]$checks.Add(@{ Name = 'IDM build is supported'; Ok = $supported; Detail = "$ver" })
        [void]$checks.Add(@{ Name = 'binary patches applied'; Ok = ($goodBytes -eq $script:Patches.Count); Detail = "$goodBytes/$($script:Patches.Count)" })
        [void]$checks.Add(@{ Name = 'signature stripped (no tamper flag)'; Ok = ($disk.Length -eq $diskEnd); Detail = "$($disk.Length) bytes" })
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
            for ($i = 0; $i -lt 10; $i++) {
                Start-Sleep -Milliseconds 700
                $idmProc.Refresh()
                if (-not $idmProc.HasExited) { $started = $true; break }
            }
        }
        $startedDetail = if ($started) { 'running' } else { 'exited immediately' }
        [void]$checks.Add(@{ Name = 'IDM starts without complaining'; Ok = $started; Detail = $startedDetail })

        # IDM only persists "idmvers" when it shuts down cleanly, so ask the
        # main window to close rather than killing the process outright.
        $licenceVer = $null
        if ($started) {
            try { [void]$idmProc.CloseMainWindow() } catch { }
            for ($i = 0; $i -lt 16; $i++) {
                Start-Sleep -Milliseconds 500
                $licenceVer = Get-RegValue $script:HkcuIdm 'idmvers'
                if ($licenceVer) { break }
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
            Say '   Do NOT press "Check for Update" - it downloads the official' 'Yellow'
            Say '   installer and replaces the patched file.' 'Yellow'
            Say '   If IDM ever updates, run this activator again; "status" shows' 'Gray'
            Say '   whether the patch is still in place.' 'Gray'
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
