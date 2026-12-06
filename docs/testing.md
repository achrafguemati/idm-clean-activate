# Testing

## Quick run

From the repository root:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\Test-Project.ps1
```

The harness needs no administrator rights and never writes to the IDM folder.

| Option | Effect |
|---|---|
| `-SkipLive` | Do not run `-Mode selftest` against a real `IDMan.exe.BAK` |
| `-SkipAnalyzer` | Do not run PSScriptAnalyzer even if installed |

It exits `0` only when every check passes.

## What the harness covers

- **Syntax** — every `.ps1` in the repo parses cleanly.
- **Patch table** — exactly 12 signatures, 24 signature bytes, 30 bytes including
  the 6 PE header bytes; every signature has matching `Offsets`/`Orig`/`New`
  counts; every pattern token is hex or `??`.
- **Known-good references** — both verified builds, valid SHA-256 strings, and a
  consistent pristine → patched mapping.
- **Helpers** — version parsing and comparison, version formatting, name
  masking, SHA-256, the wildcard pattern scanner, PE rejection of non-PE input,
  and PE parsing of a synthetic minimal image (sections, checksum and
  certificate-table offsets).
- **Launcher** — the `.cmd` uses CRLF, initialises `RC`, and propagates the exit
  code.
- **Remote helpers** — `bootstrap.ps1`, `diag.ps1` and `watch.ps1` target this
  repository and force TLS 1.2.
- **PSScriptAnalyzer** — when installed, errors and warnings fail the run.
- **Live engine** — when a pristine `IDMan.exe.BAK` exists, `-Mode selftest`
  patches it in memory and compares the result with the known-good hash.

## Manual test matrix

Run these from an elevated prompt on a real Windows machine. `status`,
`preview`, `selftest`, `diag` and `watch` do not need elevation.

| # | Command | Expected |
|---|---|---|
| 1 | `IDM_Clean_Activate.cmd help` | Usage, exit code 0, window waits |
| 2 | `IDM_Clean_Activate.cmd status` | Build, patched bytes, licence, backup, integration |
| 3 | `IDM_Clean_Activate.cmd preview` | Patch report + registry plan, "nothing was changed" |
| 4 | `IDM_Clean_Activate.cmd selftest` | `SELFTEST PASSED`, known-good hash matched |
| 5 | `IDM_Clean_Activate.cmd diag` | Full report, no writes |
| 6 | `IDM_Clean_Activate.cmd watch -Seconds 5` | Header, no writes, exits |
| 7 | `IDM_Clean_Activate.cmd` | 7 steps, 8 checks, `REGISTERED`, IDM running |
| 8 | `IDM_Clean_Activate.cmd status` | `Patched bytes: 30 / 30`, licence `Full` |
| 9 | `IDM_Clean_Activate.cmd restore -Preview` | Plan only, nothing changed |
| 10 | `IDM_Clean_Activate.cmd restore` | Binary and registry restored, updates active |
| 11 | `IDM_Clean_Activate.cmd` again | Re-registers, backup reused, checks pass |

### Elevation

`activate` and `restore` self-elevate. From an automated shell, start them like
this and read the log afterwards:

```powershell
$ps1 = (Resolve-Path .\IDM_Clean_Activate.ps1).Path
Start-Process powershell -Verb RunAs -Wait -ArgumentList @(
    '-NoProfile', '-ExecutionPolicy', 'Bypass',
    '-File', ('"' + $ps1 + '"'), '-Mode', 'activate'
)
Get-Content (Join-Path $env:LOCALAPPDATA 'IDM_Clean\activate.log') -Tail 60
```

### Offline behaviour

| Command | Expected |
|---|---|
| `-Mode activate -NoNetwork` with IDM missing | Fails clearly; nothing installed |
| `-Mode activate -NoNetwork` with IDM present | Patches without any network access |
| `-Mode preview -NoNetwork` | No network, no writes |
| `-Mode activate -NoUpdate` | Uses the installed build, no update prompt |

### Refusal behaviour

On a build whose layout is unknown, activation must:

1. print the missing signatures,
2. never write to `IDMan.exe`,
3. exit non-zero.

`-Force` must not change that. It only skips the automatic fallback installer.

### Bootstrap smoke test

`bootstrap.ps1` normally pins `main`. To test a branch or tag before it is
merged, set a simple ref name:

```powershell
$env:IDM_CLEAN_BOOTSTRAP_REF = 'v3.14.0'
powershell -NoProfile -ExecutionPolicy Bypass -File bootstrap.ps1
Remove-Item Env:\IDM_CLEAN_BOOTSTRAP_REF
```

It downloads that revision into `%TEMP%\IDM_Clean_Activate`, prints both
SHA-256 values, and runs the launcher. The value must match
`^[A-Za-z0-9._/-]{1,100}$`; anything else falls back to `main`.

### Continuous integration

`.github/workflows/ci.yml` runs the same harness on `windows-latest` with both
Windows PowerShell 5.1 and PowerShell 7, installing PSScriptAnalyzer first.

`.github/workflows/release.yml` runs on `v*` tags, repeats the tests, writes
`SHA256SUMS`, and creates or updates the GitHub release with all assets.
