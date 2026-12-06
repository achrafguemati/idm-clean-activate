<#
    IDM Clean Activate - read-only diagnostics
    ---------------------------------------------------------------------------
    Downloads the latest activator and runs its "diag" mode. It does NOT patch,
    does NOT write to the IDM folder, and does NOT need administrator rights.

    Usage:
        irm https://raw.githubusercontent.com/achrafguemati/idm-clean-activate/main/diag.ps1 | iex
#>
$ErrorActionPreference = 'Stop'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }

$repo = 'achrafguemati/idm-clean-activate'
$ua   = 'IDM-Clean-Activate-Diag'

Write-Host ''
Write-Host '  IDM Clean Activate - diagnostics' -ForegroundColor Cyan
Write-Host '  ============================================================' -ForegroundColor Cyan
Write-Host ''

try {
    $api = 'https://api.github.com/repos/' + $repo + '/commits/main'
    $sha = (Invoke-RestMethod -Uri $api -Headers @{ 'User-Agent' = $ua } -TimeoutSec 30).sha
    if (-not $sha) { throw 'GitHub returned no commit SHA.' }

    $dir = Join-Path $env:TEMP 'IDM_Clean_Diag'
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $file = Join-Path $dir 'IDM_Clean_Activate.ps1'
    $url = 'https://raw.githubusercontent.com/' + $repo + '/' + $sha + '/IDM_Clean_Activate.ps1'

    Write-Host ('  Fetching activator @ ' + $sha.Substring(0, 7) + ' ...') -ForegroundColor DarkGray
    Invoke-WebRequest -Uri $url -OutFile $file -UseBasicParsing -TimeoutSec 120 `
        -Headers @{ 'User-Agent' = $ua }
}
catch {
    Write-Host ''
    Write-Host ('  FAILED: ' + $_.Exception.Message) -ForegroundColor Red
    Write-Host '  Check your internet connection and try again.' -ForegroundColor Gray
    if (-not [Console]::IsInputRedirected) { Read-Host '  Press Enter to close' | Out-Null }
    return
}

$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
if (-not (Test-Path -LiteralPath $ps)) { $ps = 'powershell.exe' }
& $ps -NoProfile -ExecutionPolicy Bypass -File $file -Mode diag
