<#
    IDM Clean Activate - read-only diagnostics
    ---------------------------------------------------------------------------
    Downloads the latest activator and runs its "diag" mode. It does NOT patch,
    does NOT write to the IDM folder, and does NOT need administrator rights.

    Usage:
        irm https://raw.githubusercontent.com/achrafguemati/idm-clean-activate/main/diag.ps1 | iex
#>
$ErrorActionPreference = 'Stop'

Write-Host ''
Write-Host '  IDM Clean Activate - diagnostics' -ForegroundColor Cyan
Write-Host '  ============================================================' -ForegroundColor Cyan
Write-Host ''

$api = 'https://api.github.com/repos/achrafguemati/idm-clean-activate/commits/main'
try {
    $sha = (Invoke-RestMethod -Uri $api -Headers @{ 'User-Agent' = 'idm-clean-activate-diag' } -TimeoutSec 30).sha
}
catch {
    Write-Host ('  Could not resolve the latest commit: ' + $_.Exception.Message) -ForegroundColor Red
    return
}

$dir = Join-Path $env:TEMP 'IDM_Clean_Diag'
New-Item -ItemType Directory -Path $dir -Force | Out-Null
$file = Join-Path $dir 'IDM_Clean_Activate.ps1'
$url = "https://raw.githubusercontent.com/achrafguemati/idm-clean-activate/$sha/IDM_Clean_Activate.ps1"

Write-Host ('  Fetching activator @ ' + $sha.Substring(0, 7) + ' ...') -ForegroundColor DarkGray
Invoke-WebRequest -Uri $url -OutFile $file -UseBasicParsing -TimeoutSec 60

& (Join-Path $PSHOME 'powershell.exe') -NoProfile -ExecutionPolicy Bypass -File $file -Mode diag
