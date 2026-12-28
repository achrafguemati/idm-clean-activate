# AGENTS.md

Guidance for AI coding agents working in this repository.

## What this project is

`IDM_Clean_Activate` is a self-contained PowerShell activator for Internet
Download Manager 6.43. It patches `IDMan.exe` by byte signature and sets registry
values. It ships **no** third-party crack executable and must never add one.

Read `README.md` and `docs/technical-notes.md` before changing behaviour.

## Hard invariants

These are not preferences. Breaking one is a bug:

1. **Never log or print the real `FName`.** Always use `Mask-Name` (`a***a`).
   This includes exceptions, diagnostics, test output and new code paths.
2. **Never weaken the refusal path.** If a signature is missing or a target byte
   is unexpected, the script must write nothing and exit non-zero. `-Force` must
   not override this.
3. **Atomic writes only.** `IDMan.exe` is written through `Write-BytesAtomic`
   (temp file + hash + replace). Do not write it in place.
4. **Never trust an installer.** Official downloads need a valid Tonec
   Authenticode signature. Pinned fallbacks also need an exact SHA-256.
5. **No hardcoded version gate.** Support any 6.43 build whose code layout
   matches. Add signatures, not version checks.
6. **Keep the launcher open.** Errors must stay visible; the `.cmd` waits for a
   keypress and propagates the exit code.
7. **The live check is the verdict.** A run is only successful when IDM itself
   reports a full licence. Do not replace it with a file-only check.
8. **ASCII, no BOM, LF** in `.ps1` files. `.cmd` must stay CRLF
   (`.gitattributes`). Release assets are hashed, so they must stay byte-identical
   to the raw files `bootstrap.ps1` downloads.
9. **The About button is UI-only.** `IDM_Clean_About.ps1` must never write to
   `IDMan.exe`, inject code, install a service or scheduled task, or leave a
   background process running after the About window closes.

## Repository map

| Path | Purpose |
|---|---|
| `IDM_Clean_Activate.ps1` | All logic: discovery, patch engine, registry, modes |
| `IDM_Clean_Activate.cmd` | Launcher (CRLF, exit code, pause) |
| `IDM_Clean_Update.cmd` | Optional one-click install/check then About (CRLF) |
| `IDM_Clean_About.ps1` | Optional About-window button replacement (UI only) |
| `bootstrap.ps1` | `irm ... \| iex` downloader, commit-pinned |
| `diag.ps1` / `watch.ps1` | Read-only remote helpers |
| `tools/Test-Project.ps1` | Offline test harness (syntax, constants, helpers) |
| `docs/` | Technical notes, testing, release |
| `.github/workflows/` | CI and release automation |
| `.opencode/` | Project commands, agent and skill |

## Commands

```powershell
# Offline suite (no admin, never writes to IDM)
powershell -NoProfile -ExecutionPolicy Bypass -File tools\Test-Project.ps1

# Single modes
powershell -NoProfile -ExecutionPolicy Bypass -File IDM_Clean_Activate.ps1 -Mode status
powershell -NoProfile -ExecutionPolicy Bypass -File IDM_Clean_Activate.ps1 -Mode selftest
powershell -NoProfile -ExecutionPolicy Bypass -File IDM_Clean_Activate.ps1 -Mode preview -NoNetwork

# Optional desktop flow (checks state, activates if needed, then opens About)
IDM_Clean_Update.cmd
```

`activate` and `restore` self-elevate. To test them unattended, start the script
with `Start-Process -Verb RunAs -Wait` and read
`%LOCALAPPDATA%\IDM_Clean\activate.log` (see `docs/testing.md`).

## Change rules

- Bug fixes and documentation are normal changes.
- New modes, new flags, changed defaults, or changed restore semantics are
  feature changes: confirm with the user first.
- Any change to `$script:PatchSignatures` must keep the required plan at 33
  bytes unless the change is deliberate and the docs, tests and known-good
  hashes are updated together. Optional signatures (such as the 1-byte 6.43.21.9
  third-gate patch) only add bytes on builds that carry the site and need a
  `PatchedPattern` plus matching docs/tests/known-good hashes.
- Any change to the registry targets must update `$script:RegTargets`, the README
  table and the restore tests.
- Update `CHANGELOG.md` and the README when behaviour changes.
- Run `tools/Test-Project.ps1` before claiming success. Report actual output.

## Release

See `docs/release.md`. Version lives only in `$script:Version` inside
`IDM_Clean_Activate.ps1`. Tag `vX.Y.Z`, push, and publish verified assets plus
`SHA256SUMS`. Never attach the crack `.exe`/`.zip`.
