<#
    IDM Clean Activate v3.13.0
    ---------------------------------------------------------------------------
    Registers Internet Download Manager for life using ONLY the documented
    binary patch set + registry values. No third-party crack executable.

    Patch sites are found by byte signature, not fixed offsets, so any 6.43
    build whose code layout matches is supported (19.x, 20.2, and later).
    If a signature does not match, nothing is written.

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

# The patch engine finds every site by byte signature instead of a fixed file
# offset. That is what makes it work across 6.43 builds: 19.x, 20.2, and any
# later build whose code layout still matches. If a signature is not found the
# engine refuses to write, so an unknown build cannot be corrupted.
#
# Each signature is a sequence of hex bytes; "??" matches any byte. Offsets are
# relative to the start of the match. Count is the number of matches the
# signature must have - a different count means "not this build" and aborts.
#
# Where the patched byte differs from the original, the signature wildcards
# that byte and the engine accepts only Orig or New at the patch offset.
$script:PatchSignatures = @(
    # Six nag-dialog functions (one signature matches two identical copies).
    # The crack turns each function into an immediate `ret` (6A/55 -> C3).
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
$script:SiteCount = 30

# IDM re-checks for updates every 2 weeks. There is no documented switch to
# disable it, so the only practical defence is to notice when the file has been
# replaced and tell the user to re-run. `LstCheck` is pushed into the future as
# a best-effort hint; it is deliberately NOT counted as a success criterion
# because its effect could not be verified.
$script:FarFutureDate = '12/31/99'

# Pinned Internet Archive copy of the genuine, Tonec-signed 6.43 build 19
# installer, used as a known-good fallback when IDM is missing or its code
# layout is not recognised. SHA-256 and Authenticode are verified before it is
# executed, so a tampered or substituted download is rejected.
$script:InstallerSha256 = 'AB577063D4D157CACF126D38DB237886493E5888A3E1E259DFB72E95B297376B'
$script:InstallerUrls = @(
    'https://web.archive.org/web/20261130233127id_/https://download.internetdownloadmanager.com/idman643build19.exe',
    'https://web.archive.org/web/20261128162517id_/https://download.internetdownloadmanager.com/idman643build19.exe'
)
$script:InstallerFile = Join-Path $WorkDir 'idman643build19.exe'

# The official download page names the current installer (for example
# idman643build20.exe). It is read at run time so the activator can offer a
# real update instead of assuming a build. If the page cannot be read, the
# installed build is used as-is and the pinned 19.2 installer remains the
# fallback for a missing installation.
$script:DownloadPage = 'https://www.internetdownloadmanager.com/download.html'
$script:DownloadBase = 'https://download.internetdownloadmanager.com/'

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

# Applies the patch plan + strips the Authenticode certificate table.
# Returns a small report object.
function Invoke-PatchBytes {
    param([byte[]]$Bytes, $Patches)

    if (-not $Patches) { throw 'No patch plan supplied.' }

    $already = 0; $changed = 0; $unexpected = 0
    foreach ($p in $Patches) {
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

# Reads the current installer name from Tonec's official download page.
# Returns $null when the page is unreachable or its layout changed; callers
# then simply keep the installed build.
function Get-LatestIdmRelease {
    try {
        $html = (Invoke-WebRequest -Uri $script:DownloadPage -UseBasicParsing -TimeoutSec 20).Content
        $m = [regex]::Match($html, 'idman643build(\d+)\.exe')
        if (-not $m.Success) { return $null }
        $build = [int]$m.Groups[1].Value
        return [pscustomobject]@{
            Build   = $build
            Version = ('6, 43, ' + $build)
            Url     = ($script:DownloadBase + 'idman643build' + $build + '.exe')
        }
    }
    catch { return $null }
}

# Yes/no prompt. An empty answer takes the default. With no console (piped
# input, automation) the default is returned so activation can still run.
function Ask-YesNo {
    param([string]$Question, [bool]$DefaultYes = $true)
    if ([Console]::IsInputRedirected) { return $DefaultYes }
    $suffix = if ($DefaultYes) { ' [Y/n] ' } else { ' [y/N] ' }
    try { $answer = Read-Host ($Question + $suffix) }
    catch { return $DefaultYes }
    if ([string]::IsNullOrWhiteSpace($answer)) { return $DefaultYes }
    return [bool]($answer -match '^(?i)\s*y(es)?\s*$')
}

# Finds every match of a hex signature in a Latin-1 view of the binary.
# "??" matches any single byte. Regex keeps the scan fast enough for a ~7 MB
# image while the signatures stay readable.
function Find-PatternOffsets {
    param([string]$Text, [string]$Pattern)
    $sb = New-Object System.Text.StringBuilder
    foreach ($tok in $Pattern.Split(' ')) {
        if ($tok -eq '??') { [void]$sb.Append('[\s\S]') }
        else { [void]$sb.Append('\x' + $tok) }
    }
    $rx = New-Object System.Text.RegularExpressions.Regex(
        $sb.ToString(),
        [System.Text.RegularExpressions.RegexOptions]::Singleline)
    $hits = New-Object System.Collections.ArrayList
    foreach ($m in $rx.Matches($Text)) { [void]$hits.Add($m.Index) }
    return @($hits)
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

    $plan    = New-Object System.Collections.ArrayList
    $missing = New-Object System.Collections.ArrayList
    $bad     = New-Object System.Collections.ArrayList

    if (-not $Bytes -or $Bytes.Length -lt 0x200) {
        [void]$missing.Add('file is too small to be a PE image')
        return [pscustomobject]@{ Entries = @(); Missing = @($missing); Bad = @($bad); Total = 0 }
    }

    $peOff = [BitConverter]::ToInt32($Bytes, 0x3C)
    if ($peOff -lt 0x40 -or ($peOff + 0x100) -gt $Bytes.Length) {
        [void]$missing.Add('invalid PE header')
        return [pscustomobject]@{ Entries = @(); Missing = @($missing); Bad = @($bad); Total = 0 }
    }
    $opt = $peOff + 24

    # PE optional-header CheckSum low word -> 87 E5. This is the marker the
    # known-good registered file carries; IDM does not verify the checksum.
    foreach ($pair in @(@(0x40, 0x87), @(0x41, 0xE5))) {
        $off = $opt + $pair[0]
        [void]$plan.Add(@{ Off = $off; Orig = $Bytes[$off]; New = [byte]$pair[1]; Site = 'checksum' })
    }

    # Certificate Table data-directory entry -> zero. The middle four bytes
    # hold the file offset and size; both always fit in 24 bits for an IDM
    # install, so the other four bytes are already zero.
    $cert = $opt + 0x60 + 32
    foreach ($delta in @(1, 2, 4, 5)) {
        $off = $cert + $delta
        [void]$plan.Add(@{ Off = $off; Orig = $Bytes[$off]; New = [byte]0; Site = 'certificate-table' })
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
                $cur  = $Bytes[$off]
                $orig = [byte]$sig.Orig[$i]
                $new  = [byte]$sig.New[$i]
                if ($cur -ne $orig -and $cur -ne $new) {
                    [void]$bad.Add(('{0} at 0x{1:X6}: found 0x{2:X2}, expected 0x{3:X2} or 0x{4:X2}' -f $sig.Name, $off, $cur, $orig, $new))
                }
                [void]$plan.Add(@{ Off = $off; Orig = $orig; New = $new; Site = $sig.Name })
            }
        }
    }

    [pscustomobject]@{
        Entries = @($plan)
        Missing = @($missing)
        Bad     = @($bad)
        Total   = $plan.Count
    }
}

# Downloads, verifies and silently installs the known-good 6.43 build 19.
# Used as a fallback when IDM is missing or the current build's code layout is
# not recognised by the signature engine.
function Install-Idm {
    Say '  Downloading the known-good IDM 6.43 build 19 installer ...' 'Yellow'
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

# Downloads and silently installs the current official 6.43 installer.
# The URL is built from the build number found on Tonec's own download page,
# and the downloaded file must carry a valid Tonec Authenticode signature.
# No hash is pinned here because Tonec can replace the file under the same
# build number; the signature is what proves it is genuine.
function Install-LatestIdm {
    param($Release)

    $file = Join-Path $WorkDir ('idman643build' + $Release.Build + '.exe')
    Say ('  Downloading IDM ' + $Release.Version + ' ...') 'Yellow'
    Say ('  Source : ' + $Release.Url) 'DarkGray'
    Invoke-WebRequest -Uri $Release.Url -OutFile $file -UseBasicParsing -TimeoutSec 600

    $sig = Get-AuthenticodeSignature -LiteralPath $file
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notlike '*Tonec Inc.*') {
        throw ('Installer signature check failed: ' + $sig.Status)
    }
    Say '  Installer verified (Tonec signature).' 'Green'

    Stop-Idm
    Say '  Running the installer silently (/skipdlgs) ...' 'Gray'
    $p = Start-Process -FilePath $file -ArgumentList '/skipdlgs' -Wait -PassThru
    Say ('  installer exit code: ' + $p.ExitCode) 'DarkGray'
    if ($p.ExitCode -ne 0) { throw ('installer exit code ' + $p.ExitCode) }

    for ($i = 0; $i -lt 30; $i++) {
        if (Find-Idm) { break }
        Start-Sleep -Seconds 1
    }
    if (-not $script:IDMExe) {
        throw 'IDM was not found after the installer finished.'
    }
}

# Ensures IDM is installed and offers an update when the official page lists a
# newer build. Returns the installed version string, or $null when the user
# cancels. Install/update failures fall back to the pinned 19.2 installer.
function Invoke-IdmPreflight {
    Say '  [0/7] Preparing Internet Download Manager ...'
    $installed = if ($script:IDMExe -and (Test-Path $script:IDMExe)) { Get-IdmVersion $script:IDMExe } else { $null }
    $latest = Get-LatestIdmRelease

    if (-not $installed) {
        Say '        Internet Download Manager is not installed.' 'Yellow'
        $installLatest = $true
        if ($latest) {
            $installLatest = Ask-YesNo ('        Install the latest IDM ' + $latest.Version + ' and activate it?')
        }
        if (-not $installLatest) {
            Say '        cancelled; nothing was changed.' 'Gray'
            return $null
        }
        try {
            if ($latest) {
                Install-LatestIdm $latest
            }
            else {
                Say '        could not check the official download page.' 'Yellow'
                Say '        using the known-good 6.43 build 19 instead.' 'Yellow'
                Install-Idm
            }
            $installed = Get-IdmVersion $script:IDMExe
            Say ('        installed: ' + $installed) 'DarkGray'
        }
        catch {
            Say ('        latest install failed: ' + $_.Exception.Message) 'Yellow'
            Say '        falling back to the known-good 6.43 build 19 ...' 'Yellow'
            try {
                Install-Idm
                $installed = Get-IdmVersion $script:IDMExe
                Say ('        installed: ' + $installed) 'DarkGray'
            }
            catch {
                Fail ('Could not install IDM: ' + $_.Exception.Message)
                exit 1
            }
        }
    }
    elseif ($latest -and (Test-VersionOlder $installed $latest.Version)) {
        Say ('        installed build : ' + $installed) 'Yellow'
        Say ('        latest build    : ' + $latest.Version) 'Yellow'
        if (Ask-YesNo '        Update IDM to the latest build and continue?') {
            try {
                Install-LatestIdm $latest
                $installed = Get-IdmVersion $script:IDMExe
                Say ('        updated: ' + $installed) 'DarkGray'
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
        Say ('        IDM ' + $installed + ' is up to date.') 'DarkGray'
    }
    else {
        Say ('        IDM ' + $installed + ' (could not check for a newer build).') 'DarkGray'
    }

    Say ''
    return $installed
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

# Counts how many plan entries hold a recognised byte (original or patched).
function Measure-PatchSites {
    param([byte[]]$Bytes, $Plan)
    if (-not $Plan) { return 0 }
    $recognised = 0
    foreach ($p in $Plan.Entries) {
        if (Test-PatchByte $p $Bytes[$p.Off]) { $recognised++ }
    }
    return $recognised
}

# True when the backup is a pristine, signed IDM build the engine understands.
# A file patched by any tool loses its Authenticode signature, so Valid + a
# complete plan + all sites at their original bytes is a strong "safe to
# restore" signal.
function Test-PristineBackup {
    param([string]$Path)
    if (-not $Path -or -not (Test-Path $Path)) { return $false }
    if ((Get-AuthenticodeSignature -LiteralPath $Path).Status -ne 'Valid') { return $false }
    $bytes = [IO.File]::ReadAllBytes($Path)
    $plan = Get-PatchPlan $bytes
    if ($plan.Missing.Count -gt 0 -or $plan.Bad.Count -gt 0) { return $false }
    return ((Measure-PatchSites $bytes $plan) -eq $plan.Total)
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
    $plan = Get-PatchPlan $bytes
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

    if ($plan.Missing.Count -gt 0) {
        Say ('    patch sites : not recognised for this build (' + $plan.Total + ' / ' + $script:SiteCount + ' bytes found)') 'Yellow'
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
    Say '   IDM Clean Activate v3.13.0' 'Cyan'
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
        Say '  activate   Install/update IDM if needed, patch, register, verify (default)' 'Gray'
        Say '             If a newer official 6.43 build exists, it asks first.' 'DarkGray'
        Say '  status     Show current registration state' 'Gray'
        Say '  restore    Restore IDMan.exe from IDMan.exe.BAK and re-enable updates' 'Gray'
        Say '  selftest   Check the patch engine against the known-good binary' 'Gray'
        Say '  diag       Show which patch sites differ on this IDM build' 'Gray'
        Say '  watch      Watch IDMan.exe for 2 minutes and report changes' 'Gray'
        Say ''
        Say '  -Force     Skip the automatic fallback install when the patch' 'Yellow'
        Say '             signatures do not match this build (never writes an' 'DarkGray'
        Say '             unrecognised binary; it still refuses in that case)' 'DarkGray'
        exit 0
    }

    'status' {
        if (-not $script:IDMExe -or -not (Test-Path $script:IDMExe)) {
            Fail 'Internet Download Manager was not found.'
            exit 1
        }
        $bytes = [IO.File]::ReadAllBytes($script:IDMExe)
        $end = Get-EndOfSections $bytes
        $ver = Get-IdmVersion $script:IDMExe
        $plan = Get-PatchPlan $bytes
        $supported = ($plan.Missing.Count -eq 0 -and $plan.Bad.Count -eq 0)
        $patched = 0
        if ($supported) { foreach ($p in $plan.Entries) { if ($bytes[$p.Off] -eq $p.New) { $patched++ } } }
        $sig = (Get-AuthenticodeSignature -LiteralPath $script:IDMExe).Status
        $lstCheck = Get-RegValue $script:HkcuIdm 'LstCheck'

        Say ('  IDM folder      : ' + $script:IDMDir)
        Say ('  IDMan.exe build : ' + $ver + $(if ($supported) { '  (signatures matched)' } else { '  (NOT recognised)' }))
        Say ('  IDMan.exe size  : ' + $bytes.Length + ' bytes (image end ' + $end + ')')
        Say ('  Patched bytes   : ' + $(if ($supported) { "$patched / $($plan.Total)" } else { 'n/a - signatures did not match' }))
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
        if ($supported -and $patched -eq $plan.Total -and $bytes.Length -eq $end) {
            Say '  VERDICT: binary is patched. Start IDM and check Help -> About.' 'Green'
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
        exit 0
    }

    'selftest' {
        if (-not $script:IDMBak -or -not (Test-Path $script:IDMBak)) {
            Fail 'IDMan.exe.BAK (pristine reference) not found.'
            exit 1
        }
        if (-not (Test-Path $script:IDMExe)) { Fail 'IDMan.exe not found.'; exit 1 }

        Say '  Applying patch engine to IDMan.exe.BAK ...'
        $bakVer = Get-IdmVersion $script:IDMBak
        $bak = [IO.File]::ReadAllBytes($script:IDMBak)
        $plan = Get-PatchPlan $bak
        if ($plan.Missing.Count -gt 0 -or $plan.Bad.Count -gt 0) {
            Fail ('The backup build is not recognised: ' + $bakVer)
            foreach ($m in $plan.Missing) { Say ('        missing: ' + $m) 'Yellow' }
            foreach ($b in $plan.Bad) { Say ('        bad    : ' + $b) 'Yellow' }
            exit 1
        }
        $res = Invoke-PatchBytes -Bytes $bak -Patches $plan.Entries
        $mine = Get-Sha256 $res.Bytes
        $live = Get-Sha256 ([IO.File]::ReadAllBytes($script:IDMExe))
        $liveVer = Get-IdmVersion $script:IDMExe

        Say ('  backup build    : ' + $bakVer + '  (plan ' + $plan.Total + ' bytes)')
        Say ('  patches applied : ' + $res.Changed + ' (already ' + $res.Already + ', unexpected ' + $res.Unexpected + ')')
        Say ('  truncated       : ' + $res.Truncated + ' -> ' + $res.Bytes.Length + ' bytes')
        Say ('  computed sha256 : ' + $mine)
        Say ('  live IDMan.exe  : ' + $live + '  (' + $liveVer + ')')
        Say ''
        if ($mine -eq $live) {
            Say '  SELFTEST PASSED - patch engine is byte-identical to the known-good file.' 'Green'
            exit 0
        }
        Say '  SELFTEST: hashes differ (expected if the live build differs from the backup).' 'Yellow'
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
                    '32 3E' { 'pristine 20.2' }
                    default { $null }
                }
                if (-not $label) {
                    $plan = Get-PatchPlan $b
                    if ($plan.Missing.Count -gt 0 -or $plan.Bad.Count -gt 0) {
                        $label = 'unknown layout'
                    }
                    else {
                        $done = @($plan.Entries | Where-Object { $b[$_.Off] -eq $_.New }).Count
                        $label = if ($done -eq $plan.Total) { 'our patch' }
                                 elseif ($done -eq 0) { 'pristine (signatures matched)' }
                                 else { "partially patched ($done/$($plan.Total))" }
                    }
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
            Say ('        ' + $ver + '  (signatures matched, ' + $plan.Total + ' bytes)') 'DarkGray'
        }
        else {
            Say ('        installed build : ' + $ver) 'Yellow'
            Say  '        patch signatures did not match this build:' 'Yellow'
            foreach ($m in $plan.Missing) { Say ('          missing: ' + $m) 'Yellow' }
            foreach ($b in $plan.Bad)     { Say ('          bad    : ' + $b) 'Yellow' }
            Say ''

            # If another tool modified the live file, our own signed backup
            # is the trustworthy source. Only restore a backup of the same
            # build, so this never silently downgrades.
            $bakVer = if (Test-Path $script:IDMBak) { Get-IdmVersion $script:IDMBak } else { $null }
            if ($bakVer -and $bakVer -eq $ver -and (Test-PristineBackup $script:IDMBak)) {
                Say '        installed file was modified by another tool.' 'Yellow'
                Say '        restoring the pristine, signed backup first ...' 'Yellow'
                Copy-Item -LiteralPath $script:IDMBak -Destination $script:IDMExe -Force
                $bytes = [IO.File]::ReadAllBytes($script:IDMExe)
                $plan = Get-PatchPlan $bytes
                $supported = ($plan.Missing.Count -eq 0 -and $plan.Bad.Count -eq 0)
                if ($supported) {
                    Say ('        restored: ' + $plan.Total + ' patch bytes recognised') 'DarkGray'
                }
            }

            # Last resort: install the known-good build, unless -Force says
            # not to touch the installed version.
            if (-not $supported -and -not $Force) {
                Say ''
                Say '        Installing the known-good 6.43 build 19 ...' 'Yellow'
                try {
                    Install-Idm
                    $ver = Get-IdmVersion $script:IDMExe
                    $bytes = [IO.File]::ReadAllBytes($script:IDMExe)
                    $plan = Get-PatchPlan $bytes
                    $supported = ($plan.Missing.Count -eq 0 -and $plan.Bad.Count -eq 0)
                    if (-not $supported) { throw ('Installed build is still not recognised: ' + $ver) }
                    Say ('        installed: ' + $ver + '  (' + $plan.Total + ' patch bytes)') 'DarkGray'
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
        $bakVer = if (Test-Path $script:IDMBak) { Get-IdmVersion $script:IDMBak } else { $null }
        if ($bakVer -and $bakVer -ne $ver) {
            $safe = ($bakVer -replace '[^0-9]', '')
            $archive = $script:IDMBak + '.' + $safe
            if (Test-Path $archive) {
                Remove-Item -LiteralPath $script:IDMBak -Force
                Say ('        old backup for ' + $bakVer + ' already archived') 'DarkGray'
            }
            else {
                Move-Item -LiteralPath $script:IDMBak -Destination $archive -Force
                Say ('        kept backup for ' + $bakVer + ' as ' + (Split-Path $archive -Leaf)) 'DarkGray'
            }
            $bakVer = $null
        }
        if (-not $bakVer) {
            if (Test-PristineBackup $script:IDMExe) {
                Copy-Item -LiteralPath $script:IDMExe -Destination $script:IDMBak -Force
                Say ('        created backup for ' + $ver) 'DarkGray'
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
        $verifyPlan = Get-PatchPlan $disk
        $planOk = ($verifyPlan.Missing.Count -eq 0 -and $verifyPlan.Bad.Count -eq 0)
        $goodBytes = 0
        if ($planOk) {
            foreach ($p in $verifyPlan.Entries) { if ($disk[$p.Off] -eq $p.New) { $goodBytes++ } }
        }
        [void]$checks.Add(@{ Name = 'patch signatures matched'; Ok = $planOk; Detail = "$ver ($($verifyPlan.Total) bytes)" })
        [void]$checks.Add(@{ Name = 'binary patches applied'; Ok = ($planOk -and $goodBytes -eq $verifyPlan.Total -and $verifyPlan.Total -eq $script:SiteCount); Detail = "$goodBytes/$($verifyPlan.Total)" })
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

        # If the live licence check failed, do not leave a broken binary
        # behind: restore the pristine backup for this exact build.
        if (-not $isFull -and $script:IDMBak -and (Test-Path $script:IDMBak) -and
            ((Get-IdmVersion $script:IDMBak) -eq $ver) -and (Test-PristineBackup $script:IDMBak)) {
            Say '        restoring the pristine backup because the licence check failed ...' 'Yellow'
            Stop-Idm
            Copy-Item -LiteralPath $script:IDMBak -Destination $script:IDMExe -Force
            Say '        restored; no changes were kept.' 'Yellow'
            Say ''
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
