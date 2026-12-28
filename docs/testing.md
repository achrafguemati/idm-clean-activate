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
- **Patch table** — exactly 13 required signatures plus 1 optional signature
  (14 total), 27 required signature bytes, 33 required bytes including the 6 PE
  header bytes (34 on 6.43.21.9); every signature has matching
  `Offsets`/`Orig`/`New` counts; every pattern token is hex or `??`, and
  `PatchedPattern` matches the patched bytes.
- **Known-good references** - every verified build, valid SHA-256 strings, and a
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
| 7 | `IDM_Clean_Activate.cmd` | 7 steps, 9 checks, `REGISTERED`, IDM running |
| 8 | `IDM_Clean_Activate.cmd status` | `Patched bytes: 33 / 33` (`34 / 34` on 6.43.21.9), licence `Full`, `Auto update : blocked by patch (manual Help > Check for updates still works)`, `Last good build : <version>  (saved for automatic fallback)` |
| 9 | `IDM_Clean_Activate.cmd restore -Preview` | Plan only, nothing changed |
| 10 | `IDM_Clean_Activate.cmd restore` | Binary and registry restored, updates active |
| 11 | `IDM_Clean_Activate.cmd` again | Re-registers, backup reused, checks pass |
| 12 | `status` after activation | `Update check : last recorded 12/31/2099 (best-effort hint only)` |
| 13 | **Help → Check for updates** in IDM | Reaches Tonec and answers normally (no firewall error) |

The activation check list has 9 entries. The first launch after the registry
rewrite may show IDM's "registry keys had been damaged" notice (title
`Intenet Download Manager`, IDM's typo); the live check dismisses it and reports
`(dismissed IDM registry-repair notice)`. Any visible Registration dialog fails
the run.

### Automatic update check

The activator patches the helper that arms IDM's automatic update timer, so the
automatic check never runs; manual **Help → Check for updates** is a separate path
and must keep working. Verify after activation and again after restarting IDM:

| # | Step | Expected |
|---|---|---|
| 1 | Activate and confirm `status` | `Patched bytes: 33 / 33` (`34 / 34` on 6.43.21.9), `Auto update : blocked by patch (manual Help > Check for updates still works)` |
| 2 | Restart IDM and let it run (or set `LastCheckQU` old/missing) | No automatic update check or "New version ... available" notice |
| 3 | **Help → Check for updates** | Connects normally; "You are using the latest version" or shows the update dialog if a newer release exists |
| 4 | Check the download list | No "Permission denied" box, no forced upgrade |

Do not add a firewall rule or `hosts` entry to "prove" the check is off: that also
breaks the manual check. The block is in `IDM_Clean_Activate.ps1`'s auto-update patch
signature and returns after every activation/restart.

### Latest-first and last-working fallback

Run these after a successful activation:

| # | Step | Expected |
|---|---|---|
| 1 | `status` | `Last good build : <version>  (saved for automatic fallback)`; cache exists at `%LOCALAPPDATA%\IDM_Clean\last-good\IDMan.exe` + `last-good.json` |
| 2 | Run the offline tests | `installer names map to future versions` and `download page parser picks the newest release` pass (39 checks total) |
| 3 | Normal activation with network | Console says the installed build is up to date or offers the newest official build; newest installer name is discovered from Tonec's page |
| 4 | Simulate an unsupported new build (test machine/copy only) | Console names the build that could not be patched and restores the last working build saved on this PC, then finishes REGISTERED; if no cache, it uses the pinned known-good build |
| 5 | Check `%LOCALAPPDATA%\IDM_Clean\last-good\last-good.json` | `Version`, `Label`, `Sha256`, `SavedAt` present; hash matches the cached and live `IDMan.exe` |

Do not test the fallback by leaving a corrupt file in `IDMan.exe.BAK`: the
activator validates hashes and will refuse rather than restore something bad.

### About-window button (optional)

These use `IDM_Clean_Update.cmd`, `IDM_Clean_Activate.ps1` and
`IDM_Clean_About.ps1` in one folder.

| # | Step | Expected |
|---|---|---|
| 1 | Double-click `IDM_Clean_Update.cmd` with IDM already registered | Console checks status, then IDM's About opens with `Check for Updates` |
| 2 | Click the replacement button | About closes; the normal activator console opens and does its status/update flow |
| 3 | Close About with its Close button | Helper exits; IDM's native button is restored |
| 4 | Open **Help → About** directly in IDM | IDM's original `Check for Update` button is shown |
| 5 | Run the helper with `-Test` | It opens About and swaps the button, but a click only logs `TEST: would start the activator now` |

On a clean VM with no IDM, step 1 must offer the verified install first and only
open About after the activation check passes. Cancelling the install must leave
the batch at its "still not fully registered" message, not open a broken About
window.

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
