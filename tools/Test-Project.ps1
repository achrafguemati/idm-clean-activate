#Requires -Version 5.1
<#
    tools/Test-Project.ps1
    ---------------------------------------------------------------------------
    Local and CI test harness for the IDM Clean Activate project.

    It does not need administrator rights and never writes to the IDM folder.

        powershell -NoProfile -ExecutionPolicy Bypass -File tools\Test-Project.ps1

    Options:
        -SkipLive       Do not run the activator's selftest against a real IDMan.exe.BAK.
        -SkipAnalyzer   Do not run PSScriptAnalyzer even if it is installed.
#>
[CmdletBinding()]
param(
    [switch]$SkipLive,
    [switch]$SkipAnalyzer
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

$root = Split-Path -Parent $PSScriptRoot
if (-not $root) { $root = (Get-Location).Path }
$activator = Join-Path $root 'IDM_Clean_Activate.ps1'

$script:Passed = 0
$script:Failed = 0
$script:Failures = New-Object System.Collections.ArrayList

function Test-Case {
    param([string]$Name, [scriptblock]$Body)
    try {
        $result = & $Body
        if ($result -eq $false) { throw 'returned false' }
        $script:Passed++
        Write-Host ('  [ OK ] ' + $Name) -ForegroundColor Green
    }
    catch {
        $script:Failed++
        [void]$script:Failures.Add($Name + ': ' + $_.Exception.Message)
        Write-Host ('  [FAIL] ' + $Name + '  (' + $_.Exception.Message + ')') -ForegroundColor Red
    }
}

function Assert-True {
    param([bool]$Condition, [string]$Message = 'assertion failed')
    if (-not $Condition) { throw $Message }
}

function Assert-Equal {
    param($Expected, $Actual, [string]$Message = '')
    if ($Expected -ne $Actual) {
        throw ("{0} expected '{1}', got '{2}'" -f $Message, $Expected, $Actual).Trim()
    }
}

function Get-FunctionTexts {
    param([string]$Path, [string[]]$Names)
    $tokens = $null
    $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$errors)
    if ($errors.Count -gt 0) {
        throw ('Cannot parse ' + $Path + ': ' + $errors[0].Message)
    }
    $all = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true))
    $texts = New-Object System.Collections.ArrayList
    foreach ($name in $Names) {
        $fn = $all | Where-Object { $_.Name -eq $name } | Select-Object -First 1
        if (-not $fn) { throw ('Function not found in ' + $Path + ': ' + $name) }
        [void]$texts.Add($fn.Extent.Text)
    }
    return @($texts)
}

function Get-Assignment {
    param([string]$Path, [string]$LeftText)
    $tokens = $null
    $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$errors)
    $hit = $ast.Find({
        param($n)
        $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and
        $n.Left.Extent.Text -eq $LeftText
    }, $true)
    if (-not $hit) { throw ('Assignment not found: ' + $LeftText) }
    return $hit
}

Write-Host ''
Write-Host '  IDM Clean Activate - project tests' -ForegroundColor Cyan
Write-Host '  ============================================================' -ForegroundColor Cyan
Write-Host ''

# --------------------------------------------------------------------------
# 1. Syntax
# --------------------------------------------------------------------------
Write-Host '  Syntax' -ForegroundColor White
$scriptFiles = @(Get-ChildItem -LiteralPath $root -Filter '*.ps1' -File)
$scriptFiles += @(Get-ChildItem -LiteralPath (Join-Path $root 'tools') -Filter '*.ps1' -File -ErrorAction SilentlyContinue)
foreach ($file in $scriptFiles) {
    Test-Case ('parse ' + $file.Name) {
        $tokens = $null
        $errors = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$errors)
        if ($errors.Count -gt 0) {
            throw ($errors[0].Message + ' at line ' + $errors[0].Extent.StartLineNumber)
        }
        $true
    }
}
Write-Host ''

# --------------------------------------------------------------------------
# 2. Constants
# --------------------------------------------------------------------------
Write-Host '  Patch table and references' -ForegroundColor White
$sigAst = Get-Assignment $activator '$script:PatchSignatures'
. ([scriptblock]::Create($sigAst.Extent.Text))

Test-Case 'patch table has 14 signatures (13 required + 1 optional)' {
    $all = @($script:PatchSignatures)
    Assert-Equal 14 $all.Count
    $optional = @($all | Where-Object { $_.ContainsKey('Optional') -and $_.Optional })
    Assert-Equal 1 $optional.Count 'optional signatures'
    Assert-Equal 13 ($all.Count - $optional.Count) 'required signatures'
    $true
}
Test-Case 'patch plan is 33 required bytes plus 1 optional byte' {
    $required = @($script:PatchSignatures | Where-Object { -not ($_.ContainsKey('Optional') -and $_.Optional) })
    $optional = @($script:PatchSignatures | Where-Object { $_.ContainsKey('Optional') -and $_.Optional })
    $sigBytes = ($required | ForEach-Object { $_.Offsets.Count * $_.Count } | Measure-Object -Sum).Sum
    Assert-Equal 27 $sigBytes 'required signature bytes'
    Assert-Equal 33 (6 + $sigBytes) 'required signature + PE bytes'
    $optBytes = ($optional | ForEach-Object { $_.Offsets.Count * $_.Count } | Measure-Object -Sum).Sum
    Assert-Equal 1 $optBytes 'optional signature bytes'
    Assert-Equal 34 (6 + $sigBytes + $optBytes) '6.43.21.9 plan bytes'
    $true
}
Test-Case 'every signature is internally consistent' {
    foreach ($sig in @($script:PatchSignatures)) {
        Assert-True ([bool]$sig.Name) 'signature without a name'
        Assert-True ([bool]$sig.Pattern) ($sig.Name + ' has no pattern')
        Assert-True ($sig.Count -ge 1) ($sig.Name + ' has a bad count')
        Assert-Equal $sig.Offsets.Count $sig.Orig.Count ($sig.Name + ' offsets/orig')
        Assert-Equal $sig.Offsets.Count $sig.New.Count ($sig.Name + ' offsets/new')
        foreach ($o in $sig.Offsets) { Assert-True ($o -ge 0) ($sig.Name + ' negative offset') }
        if ($sig.ContainsKey('Optional')) {
            Assert-True ($sig.Optional -is [bool]) ($sig.Name + ' Optional must be a bool')
        }
        if ($sig.ContainsKey('PatchedPattern')) {
            $rawTokens = @($sig.Pattern.Split(' '))
            $patTokens = @($sig.PatchedPattern.Split(' '))
            Assert-Equal $rawTokens.Count $patTokens.Count ($sig.Name + ' patched pattern length')
            for ($j = 0; $j -lt $sig.Offsets.Count; $j++) {
                $o = [int]$sig.Offsets[$j]
                Assert-True ($o -lt $rawTokens.Count) ($sig.Name + ' offset out of range')
                Assert-Equal (('{0:X2}' -f [int]$sig.Orig[$j])) $rawTokens[$o].ToUpperInvariant() ($sig.Name + ' original byte at offset ' + $o)
                Assert-Equal (('{0:X2}' -f [int]$sig.New[$j])) $patTokens[$o].ToUpperInvariant() ($sig.Name + ' patched byte at offset ' + $o)
            }
        }
    }
    $true
}
Test-Case 'pattern tokens are hex bytes or wildcards' {
    foreach ($sig in @($script:PatchSignatures)) {
        $patterns = @($sig.Pattern)
        if ($sig.ContainsKey('PatchedPattern')) { $patterns += $sig.PatchedPattern }
        foreach ($pattern in $patterns) {
            foreach ($tok in $pattern.Split(' ')) {
                Assert-True (($tok -eq '??') -or ($tok -match '^[0-9A-Fa-f]{2}$')) ($sig.Name + ' bad token ' + $tok)
            }
        }
    }
    $true
}
Test-Case 'no Say call passes a bare + as its colour' {
    # In command argument mode "Say 'text' + $x 'Green'" binds "+" to
    # -ForegroundColor. A concatenation must be wrapped in parentheses.
    $parseTokens = $null
    $parseErrors = $null
    $scriptAst = [System.Management.Automation.Language.Parser]::ParseFile(
        $activator, [ref]$parseTokens, [ref]$parseErrors)
    $badCalls = @($scriptAst.FindAll({
                param($node)
                if ($node -isnot [System.Management.Automation.Language.CommandAst]) { return $false }
                $name = $node.GetCommandName()
                if ($name -ne 'Say' -and $name -ne 'Say-LogOnly') { return $false }
                foreach ($element in $node.CommandElements) {
                    if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst] -and
                        $element.Value -eq '+') { return $true }
                }
                return $false
            }, $true))
    foreach ($call in $badCalls) {
        Assert-True $false ('line ' + $call.Extent.StartLineNumber + ' binds + as the colour')
    }
    Assert-Equal 0 $badCalls.Count
    $true
}

$knownAst = Get-Assignment $activator '$script:KnownGood'
$patchedAst = Get-Assignment $activator '$script:KnownPatched'
$futureAst = Get-Assignment $activator '$script:FarFutureDate'
. ([scriptblock]::Create($knownAst.Extent.Text))
. ([scriptblock]::Create($patchedAst.Extent.Text))
. ([scriptblock]::Create($futureAst.Extent.Text))

Test-Case 'known-good table has all verified builds' {
    Assert-Equal 4 $script:KnownGood.Count
    Assert-Equal 4 $script:KnownPatched.Count
    foreach ($key in $script:KnownGood.Keys) {
        Assert-True ($key -match '^[0-9A-F]{64}$') 'pristine hash is not SHA-256 hex'
        $patched = $script:KnownGood[$key].Patched
        Assert-True ($patched -match '^[0-9A-F]{64}$') 'patched hash is not SHA-256 hex'
        Assert-True ($script:KnownPatched.ContainsKey($patched)) 'patched hash is not in the reverse table'
    }
    $true
}
Write-Host ''

# --------------------------------------------------------------------------
# 3. Helper functions
# --------------------------------------------------------------------------
Write-Host '  Helper functions' -ForegroundColor White
$script:Invariant = [Globalization.CultureInfo]::InvariantCulture
$helperTexts = Get-FunctionTexts $activator @(
    'Get-VersionParts', 'Test-VersionOlder', 'Format-Version', 'Format-BuildLabel',
    'Mask-Name', 'Get-Sha256', 'Get-PeInfo', 'Get-EndOfSections', 'Get-ChecksumOffset',
    'Test-PatchByte', 'Find-PatternOffsets', 'Test-ActivationState',
    'ConvertFrom-IdmInstallerName', 'Find-IdmReleaseInHtml'
)
foreach ($text in $helperTexts) { . ([scriptblock]::Create($text)) }
$script:PatternCache = @{}
$script:DownloadBase = 'https://download.internetdownloadmanager.com/'

Test-Case 'version parsing' {
    Assert-Equal '6.43.20.2' ((Get-VersionParts '6, 43, 20, 2') -join '.')
    Assert-Equal '6.43.20' ((Get-VersionParts '6, 43, 20') -join '.')
    Assert-True ($null -eq (Get-VersionParts 'not a version')) 'garbage parsed as a version'
    $true
}
Test-Case 'version comparison' {
    Assert-True (Test-VersionOlder '6, 43, 19, 2' '6, 43, 20')
    Assert-True (-not (Test-VersionOlder '6, 43, 20, 2' '6, 43, 20'))
    Assert-True (-not (Test-VersionOlder '6, 43, 20' '6, 43, 20'))
    Assert-True (Test-VersionOlder '6, 43, 9, 0' '6, 43, 10')
    $true
}
Test-Case 'version formatting' {
    Assert-Equal '6.43.20.2' (Format-Version '6, 43, 20, 2')
    Assert-Equal '6.43 build 20' (Format-BuildLabel '6, 43, 20')
    $true
}
Test-Case 'installer names map to future versions' {
    $a = ConvertFrom-IdmInstallerName 'idman643build21.exe'
    Assert-Equal '6, 43, 21' $a.Version
    Assert-Equal '6.43 build 21' $a.Label
    $b = ConvertFrom-IdmInstallerName 'IDMAN74BUILD1.EXE'
    Assert-Equal '7, 4, 1' $b.Version
    Assert-Equal '7.4 build 1' $b.Label
    $c = ConvertFrom-IdmInstallerName 'idman704build2.exe'
    Assert-Equal '7, 4, 2' $c.Version
    Assert-Equal '7.4 build 2' $c.Label
    Assert-True ($null -eq (ConvertFrom-IdmInstallerName 'idman643build.exe')) 'malformed name accepted'
    Assert-True ($null -eq (ConvertFrom-IdmInstallerName 'idman643build21.exe.bak')) 'suffixed name accepted'
    $true
}
Test-Case 'download page parser picks the newest release' {
    $html = '<a href="https://example.invalid/old/idman643build19.exe">old</a>' +
            '<a href="/idman643build21.exe">current</a>' +
            '<a href="https://cdn.internetdownloadmanager.com/idman74build1.exe">future</a>' +
            '<a href="idman704build2.exe">future minor</a>'
    $rel = Find-IdmReleaseInHtml $html
    Assert-True ($null -ne $rel) 'no release found'
    Assert-Equal '7, 4, 2' $rel.Version
    Assert-Equal '7.4 build 2' $rel.Label
    Assert-Equal 'https://download.internetdownloadmanager.com/idman704build2.exe' $rel.Url
    $script:DownloadBase = 'https://download.internetdownloadmanager.com/'
    $true
}
Test-Case 'account names are masked' {
    Assert-Equal '<not set>' (Mask-Name '')
    Assert-Equal '**' (Mask-Name 'ab')
    Assert-Equal 'a***a' (Mask-Name 'achra')
    $true
}
Test-Case 'already-activated registry state is detected' {
    $user = if ($env:USERNAME) { $env:USERNAME } else { [Environment]::UserName }
    $base = @(
        [pscustomobject]@{ Name = 'FName'; Exists = $true; Value = $user }
        [pscustomobject]@{ Name = 'LName'; Exists = $true; Value = '' }
        [pscustomobject]@{ Name = 'Registered'; Exists = $true; Value = 1 }
        [pscustomobject]@{ Name = 'idmvers'; Exists = $false; Value = $null }
        [pscustomobject]@{ Name = 'Serial'; Exists = $false; Value = $null }
        [pscustomobject]@{ Name = 'LstCheck'; Exists = $true; Value = $script:FarFutureDate }
        [pscustomobject]@{ Name = 'AdvIntDriverEnabled2'; Exists = $true; Value = 1 }
    )
    Assert-True (Test-ActivationState $base) 'activated state not detected'

    $withSerial = @($base | ForEach-Object { $_.PSObject.Copy() })
    $withSerial[4].Exists = $true
    $withSerial[4].Value = 'ABC123'
    Assert-True (-not (Test-ActivationState $withSerial)) 'a real serial was treated as our activation'

    $notRegistered = @($base | ForEach-Object { $_.PSObject.Copy() })
    $notRegistered[2].Value = 0
    Assert-True (-not (Test-ActivationState $notRegistered)) 'Registered=0 was treated as activated'

    # IDM regenerates idmvers after activation, so its presence must not hide
    # the fact that this is already our own activated state.
    $withVersion = @($base | ForEach-Object { $_.PSObject.Copy() })
    $withVersion[3].Exists = $true
    $withVersion[3].Value = 'v6.43b20 Full'
    Assert-True (Test-ActivationState $withVersion) 'idmvers alone defeated activated-state detection'

    $otherDate = @($base | ForEach-Object { $_.PSObject.Copy() })
    $otherDate[5].Value = '01/01/26'
    Assert-True (Test-ActivationState $otherDate) 'LstCheck was wrongly part of the fingerprint'
    $true
}
Test-Case 'update-check hint is a real far-future date' {
    Assert-True ($script:FarFutureDate -match '^\d{2}/\d{2}/\d{4}$') 'LstCheck hint is not dd/MM/yyyy with a four-digit year'
    $date = [datetime]::ParseExact($script:FarFutureDate, 'MM/dd/yyyy', $script:Invariant)
    Assert-True ($date.Year -ge 2099) 'LstCheck hint is not far in the future (a two-digit year can read as 1999)'
    $true
}
Test-Case 'SHA-256 matches the .NET implementation' {
    $expected = ([BitConverter]::ToString(
        [Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::ASCII.GetBytes('abc')))).Replace('-', '')
    Assert-Equal $expected (Get-Sha256 ([Text.Encoding]::ASCII.GetBytes('abc')))
    $true
}
Test-Case 'signature scanner finds wildcard matches' {
    $bytes = [byte[]](0x00, 0xDE, 0xAD, 0x11, 0xEF, 0xDE, 0xAD, 0x22, 0xEF)
    $hits = @(Find-PatternOffsets ([Text.Encoding]::GetEncoding(28591).GetString($bytes)) 'DE AD ?? EF')
    Assert-Equal 2 $hits.Count
    Assert-Equal 1 $hits[0]
    Assert-Equal 5 $hits[1]
    $true
}
Test-Case 'PE parser rejects non-PE input' {
    $info = Get-PeInfo ([byte[]](1..64))
    Assert-True (-not $info.Ok) 'random bytes were accepted as PE'
    Assert-True ([bool]$info.Reason) 'no rejection reason'
    $true
}
Test-Case 'PE parser reads a minimal image' {
    # 0x400-byte image: MZ, PE at 0x80, one section whose raw data ends at 0x300.
    $bytes = New-Object byte[] 0x400
    $bytes[0] = 0x4D; $bytes[1] = 0x5A
    [BitConverter]::GetBytes([int]0x80).CopyTo($bytes, 0x3C)
    $pe = 0x80
    $bytes[$pe] = 0x50; $bytes[$pe + 1] = 0x45
    [BitConverter]::GetBytes([uint16]1).CopyTo($bytes, $pe + 6)      # sections
    [BitConverter]::GetBytes([uint16]0xE0).CopyTo($bytes, $pe + 20)  # optional header size
    $opt = $pe + 24
    [BitConverter]::GetBytes([uint16]0x10B).CopyTo($bytes, $opt)     # PE32
    [BitConverter]::GetBytes([uint32]5).CopyTo($bytes, $opt + 0x5C)  # data directories
    $sec = $opt + 0xE0
    [BitConverter]::GetBytes([uint32]0x100).CopyTo($bytes, $sec + 16) # raw size
    [BitConverter]::GetBytes([uint32]0x200).CopyTo($bytes, $sec + 20) # raw pointer
    $info = Get-PeInfo $bytes
    Assert-True $info.Ok ('PE rejected: ' + $info.Reason)
    Assert-Equal 0x300 $info.End
    Assert-Equal ($opt + 0x40) $info.Checksum
    Assert-Equal ($opt + 0x80) $info.CertEntry
    Assert-Equal 0x300 (Get-EndOfSections $bytes)
    Assert-Equal ($opt + 0x40) (Get-ChecksumOffset $bytes)
    $true
}
Write-Host ''

# --------------------------------------------------------------------------
# 4. Launcher / script hygiene
# --------------------------------------------------------------------------
Write-Host '  Launcher and scripts' -ForegroundColor White
Test-Case 'launchers use CRLF line endings' {
    foreach ($name in @('IDM_Clean_Activate.cmd', 'IDM_Clean_Update.cmd')) {
        $p = Join-Path $root $name
        Assert-True (Test-Path -LiteralPath $p) ($name + ' is missing')
        $text = [IO.File]::ReadAllText($p)
        Assert-True ($text.Contains("`r`n")) ($name + ': no CRLF found')
        Assert-True (-not ($text -match '(?<!`r)`n')) ($name + ': found a bare LF')
    }
    $true
}
Test-Case 'update launcher routes status -> activate -> About' {
    $text = [IO.File]::ReadAllText((Join-Path $root 'IDM_Clean_Update.cmd'))
    Assert-True ($text.Contains('IDM_Clean_Activate.ps1')) 'activator is not referenced'
    Assert-True ($text.Contains('IDM_Clean_About.ps1')) 'About helper is not referenced'
    Assert-True ($text.Contains('-Mode status')) 'status check is missing'
    Assert-True ($text.Contains('-Mode activate')) 'activation is missing'
    Assert-True ($text.Contains(':notready')) 'no guard after a cancelled activation'
    Assert-True ($text.Contains('exit /b')) 'exit code is not propagated'
    $true
}
Test-Case 'About helper targets the real About command and button' {
    $text = [IO.File]::ReadAllText((Join-Path $root 'IDM_Clean_About.ps1'))
    Assert-True ($text.Contains('32786')) 'About menu command 32786 is missing'
    Assert-True ($text.Contains('1161')) 'native Check-for-Update control id 1161 is missing'
    Assert-True ($text.Contains('Detach()')) 'native button is never restored'
    $true
}
Test-Case 'About helper never reads the account name' {
    $text = [IO.File]::ReadAllText((Join-Path $root 'IDM_Clean_About.ps1'))
    Assert-True (-not ($text -match '(?i)\bFName\b')) 'FName is referenced'
    Assert-True (-not ($text -match '(?i)\$env:USERNAME')) 'USERNAME is referenced'
    $true
}
Test-Case 'PowerShell files use LF line endings' {
    $bad = @()
    foreach ($file in @(Get-ChildItem -LiteralPath $root -Recurse -Filter *.ps1 -File)) {
        if ($file.FullName -match '[\\/]\.git[\\/]') { continue }
        $bytes = [IO.File]::ReadAllBytes($file.FullName)
        for ($i = 0; $i -lt $bytes.Length - 1; $i++) {
            if ($bytes[$i] -eq 13 -and $bytes[$i + 1] -eq 10) { $bad += $file.Name; break }
        }
    }
    Assert-True ($bad.Count -eq 0) ('CRLF found in: ' + ($bad -join ', '))
    $true
}
Test-Case 'line-ending rules are pinned in .gitattributes' {
    $text = [IO.File]::ReadAllText((Join-Path $root '.gitattributes'))
    Assert-True ($text -match '(?m)^\*\.ps1\s+text\s+eol=lf\s*$') '*.ps1 is not pinned to LF'
    Assert-True ($text -match '(?m)^\*\.yml\s+text\s+eol=lf\s*$') '*.yml is not pinned to LF'
    Assert-True ($text -match '(?m)^\*\.cmd\s+-text\s*$') '*.cmd is not kept byte-exact'
    $true
}
Test-Case 'launcher never exits with an undefined code' {
    $text = [IO.File]::ReadAllText((Join-Path $root 'IDM_Clean_Activate.cmd'))
    Assert-True ($text -match '(?m)^set "RC=1"') 'RC is not initialised'
    Assert-True ($text -match 'endlocal & exit /b %RC%') 'exit code is not propagated'
    $true
}
Test-Case 'bootstrap, diag and watch target the same repository' {
    foreach ($name in @('bootstrap.ps1', 'diag.ps1', 'watch.ps1')) {
        $text = [IO.File]::ReadAllText((Join-Path $root $name))
        Assert-True ($text.Contains('achrafguemati/idm-clean-activate')) ($name + ' has no repo reference')
        Assert-True ($text.Contains('Tls12')) ($name + ' does not force TLS 1.2')
    }
    $true
}

Write-Host ''

# --------------------------------------------------------------------------
# 5. PSScriptAnalyzer
# --------------------------------------------------------------------------
if (-not $SkipAnalyzer) {
    Write-Host '  PSScriptAnalyzer' -ForegroundColor White
    $analyzer = Get-Module -ListAvailable -Name PSScriptAnalyzer | Select-Object -First 1
    if (-not $analyzer) {
        Write-Host '  [SKIP] PSScriptAnalyzer is not installed' -ForegroundColor Yellow
    }
    else {
        Import-Module PSScriptAnalyzer -ErrorAction Stop
        $settings = @{
            Severity     = @('Error', 'Warning')
            # Style rules that fight this codebase's domain language or its
            # deliberate best-effort error handling. Real defects still fail.
            ExcludeRules = @(
                'PSAvoidUsingWriteHost',
                'PSUseShouldProcessForStateChangingFunctions',
                'PSUseSingularNouns',
                'PSUseApprovedVerbs',
                'PSAvoidUsingEmptyCatchBlock'
            )
        }
        foreach ($file in $scriptFiles) {
            Test-Case ('analyze ' + $file.Name) {
                $findings = @(Invoke-ScriptAnalyzer -Path $file.FullName -Settings $settings)
                if ($findings.Count -gt 0) {
                    $first = $findings[0]
                    throw ('{0} at line {1}: {2}' -f $first.RuleName, $first.Line, $first.Message)
                }
                $true
            }
        }
    }
    Write-Host ''
}

# --------------------------------------------------------------------------
# 6. Live engine selftest
# --------------------------------------------------------------------------
if (-not $SkipLive) {
    Write-Host '  Patch engine (live IDMan.exe.BAK)' -ForegroundColor White
    $bak = Join-Path (Join-Path ${env:ProgramFiles(x86)} 'Internet Download Manager') 'IDMan.exe.BAK'
    if (-not (Test-Path -LiteralPath $bak)) {
        Write-Host '  [SKIP] no pristine IDMan.exe.BAK on this machine' -ForegroundColor Yellow
    }
    else {
        Test-Case 'activator selftest passes' {
            $out = & (Join-Path $PSHOME 'powershell.exe') -NoProfile -ExecutionPolicy Bypass -File $activator -Mode selftest 2>&1
            $text = ($out | Out-String)
            if ($LASTEXITCODE -ne 0) { throw ('selftest exit ' + $LASTEXITCODE) }
            Assert-True ($text -match 'SELFTEST PASSED') 'selftest did not report success'
            $true
        }
    }
    Write-Host ''
}

# --------------------------------------------------------------------------
# Summary
# --------------------------------------------------------------------------
Write-Host '  ============================================================' -ForegroundColor Cyan
if ($script:Failed -eq 0) {
    Write-Host ('  ALL TESTS PASSED (' + $script:Passed + ' checks).') -ForegroundColor Green
    exit 0
}
Write-Host ('  ' + $script:Failed + ' TEST(S) FAILED, ' + $script:Passed + ' passed.') -ForegroundColor Red
foreach ($f in $script:Failures) { Write-Host ('    - ' + $f) -ForegroundColor Red }
exit 1
