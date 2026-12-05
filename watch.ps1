<#
    IDM Clean Activate - file-change watcher
    ---------------------------------------------------------------------------
    Downloads the latest activator and runs its "watch" mode. It does NOT
    patch, does NOT write to the IDM folder, and does NOT need admin rights.

    Start this, then close/restart IDM. Every change to IDMan.exe is printed
    with its size, marker bytes and timestamp.

    Usage:
        irm https://raw.githubusercontent.com/achrafguemati/idm-clean-activate/main/watch.ps1 | iex
#>
$ErrorActionPreference = 'Stop'

Write-Host ''
Write-Host '  IDM Clean Activate - file watcher' -ForegroundColor Cyan
Write-Host '  ============================================================' -ForegroundColor Cyan
Write-Host ''

$api = 'https://api.github.com/repos/achrafguemati/idm-clean-activate/commits/main'
try {
    $sha = (Invoke-RestMethod -Uri $api -Headers @{ 'User-Agent' = 'idm-clean-activate-watch' } -TimeoutSec 30).sha
}
catch {
    Write-Host ('  Could not resolve the latest commit: ' + $_.Exception.Message) -ForegroundColor Red
    return
}

$dir = Join-Path $env:TEMP 'IDM_Clean_Watch'
New-Item -ItemType Directory -Path $dir -Force | Out-Null
$file = Join-Path $dir 'IDM_Clean_Activate.ps1'
$url = "https://raw.githubusercontent.com/achrafguemati/idm-clean-activate/$sha/IDM_Clean_Activate.ps1"

Write-Host ('  Fetching activator @ ' + $sha.Substring(0, 7) + ' ...') -ForegroundColor DarkGray
Invoke-WebRequest -Uri $url -OutFile $file -UseBasicParsing -TimeoutSec 60

& (Join-Path $PSHOME 'powershell.exe') -NoProfile -ExecutionPolicy Bypass -File $file -Mode watch
