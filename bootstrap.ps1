<#
    IDM Clean Activate - one-line bootstrap
    ---------------------------------------------------------------------------
    Downloads the activator into a temporary folder and runs it.

    Usage:
        irm https://raw.githubusercontent.com/achrafguemati/idm-clean-activate/main/bootstrap.ps1 | iex

    Why a bootstrap instead of piping the activator itself:
    the activator needs to relaunch itself elevated, which requires a real file
    path ($PSCommandPath). Code that arrives through a pipe has no file path, so
    it is downloaded to disk first and executed from there.
#>
$ErrorActionPreference = 'Stop'

$base = 'https://raw.githubusercontent.com/achrafguemati/idm-clean-activate/main'
$dir  = Join-Path $env:TEMP 'IDM_Clean_Activate'
$files = @('IDM_Clean_Activate.ps1', 'IDM_Clean_Activate.cmd')

Write-Host ''
Write-Host '  IDM Clean Activate - bootstrap' -ForegroundColor Cyan
Write-Host '  ============================================================' -ForegroundColor Cyan
Write-Host ''
Write-Host ("  Source : " + $base) -ForegroundColor DarkGray
Write-Host ("  Target : " + $dir) -ForegroundColor DarkGray
Write-Host ''

New-Item -ItemType Directory -Path $dir -Force | Out-Null

$hashes = @()
foreach ($f in $files) {
    $dest = Join-Path $dir $f
    Write-Host ("  Downloading {0} ..." -f $f) -ForegroundColor Gray
    Invoke-WebRequest -Uri ("$base/$f") -OutFile $dest -UseBasicParsing
    $hashes += [pscustomobject]@{
        File = $f
        Sha256 = (Get-FileHash -Algorithm SHA256 -Path $dest).Hash
    }
}

Write-Host ''
Write-Host '  Downloaded (SHA-256):' -ForegroundColor Gray
foreach ($h in $hashes) {
    Write-Host ("    {0}  {1}" -f $h.Sha256, $h.File) -ForegroundColor DarkGray
}
Write-Host ''
Write-Host '  Verify these hashes against the GitHub release if you want to be sure.' -ForegroundColor DarkGray
Write-Host '  A UAC prompt will appear next - approve it to continue.' -ForegroundColor Yellow
Write-Host ''

$cmd = Join-Path $dir 'IDM_Clean_Activate.cmd'
& $cmd
