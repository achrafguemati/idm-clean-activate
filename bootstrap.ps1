<#
    IDM Clean Activate - one-line bootstrap
    ---------------------------------------------------------------------------
    Downloads the activator into a temporary folder and runs it.

    Usage (PowerShell):
        irm https://raw.githubusercontent.com/achrafguemati/idm-clean-activate/main/bootstrap.ps1 | iex

    Why a bootstrap instead of piping the activator itself:
    the activator needs to relaunch itself elevated, which requires a real file
    path ($PSCommandPath). Code that arrives through a pipe has no file path, so
    it is downloaded to disk first and executed from there.

    The download is pinned to a specific commit so the two files always come
    from the same revision, even if main changes while this runs.
#>
$ErrorActionPreference = 'Stop'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }

$repo = 'achrafguemati/idm-clean-activate'
# Allow testing a branch or tag without editing the file. Only simple ref names
# are accepted so the value cannot change the host or path.
$ref  = if ($env:IDM_CLEAN_BOOTSTRAP_REF -match '^[A-Za-z0-9._/-]{1,100}$') { $env:IDM_CLEAN_BOOTSTRAP_REF } else { 'main' }
$api  = 'https://api.github.com/repos/' + $repo + '/commits/' + $ref
$ua   = 'IDM-Clean-Activate-Bootstrap'
$dir  = Join-Path $env:TEMP 'IDM_Clean_Activate'
$files = @('IDM_Clean_Activate.ps1', 'IDM_Clean_Activate.cmd')

function Wait-Key {
    if (-not [Console]::IsInputRedirected) {
        Write-Host ''
        Read-Host '  Press Enter to close' | Out-Null
    }
}

Write-Host ''
Write-Host '  IDM Clean Activate - bootstrap' -ForegroundColor Cyan
Write-Host '  ============================================================' -ForegroundColor Cyan
Write-Host ''

try {
    Write-Host '  Resolving the latest release revision ...' -ForegroundColor DarkGray
    $sha = (Invoke-RestMethod -Uri $api -Headers @{ 'User-Agent' = $ua } -TimeoutSec 30).sha
    if (-not $sha) { throw 'GitHub returned no commit SHA.' }
    $base = 'https://raw.githubusercontent.com/' + $repo + '/' + $sha
    Write-Host ('  Revision : ' + $sha.Substring(0, 7)) -ForegroundColor DarkGray
    Write-Host ('  Target   : ' + $dir) -ForegroundColor DarkGray
    Write-Host ''

    New-Item -ItemType Directory -Path $dir -Force | Out-Null

    $hashes = @()
    foreach ($f in $files) {
        $dest = Join-Path $dir $f
        Write-Host ("  Downloading {0} ..." -f $f) -ForegroundColor Gray
        Invoke-WebRequest -Uri ($base + '/' + $f) -OutFile $dest -UseBasicParsing -TimeoutSec 120 `
            -Headers @{ 'User-Agent' = $ua }
        $hashes += [pscustomobject]@{
            File   = $f
            Sha256 = (Get-FileHash -Algorithm SHA256 -Path $dest).Hash
        }
    }

    Write-Host ''
    Write-Host '  Downloaded (SHA-256):' -ForegroundColor Gray
    foreach ($h in $hashes) {
        Write-Host ("    {0}  {1}" -f $h.Sha256, $h.File) -ForegroundColor DarkGray
    }
    Write-Host ''
    Write-Host '  Compare these hashes with the GitHub release if you want to be sure.' -ForegroundColor DarkGray
    Write-Host '  A UAC prompt will appear next - approve it to continue.' -ForegroundColor Yellow
    Write-Host ''

    $cmd = Join-Path $dir 'IDM_Clean_Activate.cmd'
    & $cmd
    $rc = $LASTEXITCODE
}
catch {
    Write-Host ''
    Write-Host ('  FAILED: ' + $_.Exception.Message) -ForegroundColor Red
    Write-Host '  Check your internet connection and try again.' -ForegroundColor Gray
    Write-Host '  Nothing was installed or changed.' -ForegroundColor Gray
    Wait-Key
    if ($PSCommandPath) { exit 1 }
    return
}

if ($rc -ne 0) {
    Write-Host ('  The activator finished with exit code ' + $rc + '.') -ForegroundColor Red
}
if ($PSCommandPath) { exit $rc }
