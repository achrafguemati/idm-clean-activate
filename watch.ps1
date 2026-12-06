<#
    IDM Clean Activate - file-change watcher
    ---------------------------------------------------------------------------
    Downloads the latest activator and runs its "watch" mode. It does NOT
    patch, does NOT write to the IDM folder, and does NOT need admin rights.

    Start this, then close/restart IDM. Every change to IDMan.exe is printed
    with its size, marker bytes and timestamp.

    Usage:
        irm https://raw.githubusercontent.com/achrafguemati/idm-clean-activate/main/watch.ps1 | iex

    Optional arguments (when run as a file):
        watch.ps1 -Seconds 300
#>
param(
    [ValidateRange(1, 3600)]
    [int]$Seconds = 120
)
$ErrorActionPreference = 'Stop'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }

$repo = 'achrafguemati/idm-clean-activate'
$ua   = 'IDM-Clean-Activate-Watch'

Write-Host ''
Write-Host '  IDM Clean Activate - file watcher' -ForegroundColor Cyan
Write-Host '  ============================================================' -ForegroundColor Cyan
Write-Host ''

try {
    $api = 'https://api.github.com/repos/' + $repo + '/commits/main'
    $sha = (Invoke-RestMethod -Uri $api -Headers @{ 'User-Agent' = $ua } -TimeoutSec 30).sha
    if (-not $sha) { throw 'GitHub returned no commit SHA.' }

    $dir = Join-Path $env:TEMP 'IDM_Clean_Watch'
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
& $ps -NoProfile -ExecutionPolicy Bypass -File $file -Mode watch -Seconds $Seconds
