---
name: IDM Clean Activate
description: Project knowledge for the IDM Clean Activate PowerShell activator: patch table, invariants, tests and release flow
---

# IDM Clean Activate — project skill

Use this when working on the activator itself. Read `AGENTS.md` first.

## What activation does

1. Find IDM (`HKCU\Software\DownloadManager\ExePath`, App Paths, uninstall
   entries, default folders).
2. Offer install/update from Tonec's page; verify the installer signature.
3. Back up the pristine `IDMan.exe` to `IDMan.exe.BAK`.
4. Patch 30 bytes found by signature, strip the certificate table, truncate at
   the last PE section.
5. Save and set registry values.
6. Verify the file, registry and a live IDM launch (`idmvers` must say `Full`).
7. Relaunch IDM at normal integrity.

## Patch table

12 signatures, 24 signature bytes, plus 2 checksum + 4 certificate bytes = 30.

Groups:

- 6 nag dialogs (`PUSH` → `RET`), one signature matches twice (7 bytes)
- trial state (`TEST` → `XOR`), 1 byte
- licence counter (`AND/ADD` → `MOV EAX,0x7FFFFFFF`), 6 bytes
- registration check (`JE` → `JMP`), 2 sites
- trial branch (`JNZ` → `NOP`+`JMP`), 2 bytes
- download nag (`JE` → `JMP`), 1 byte
- trial counter pair, 5 bytes

Known-good:

| Build | Pristine | Patched |
|---|---|---|
| 6.43.19.2 | `CD14784A…D1F5` | `BF64852A…2C07` |
| 6.43.20.2 | `8C7DD064…E099` | `7DC3C342…631C` |

Full hashes are in `$script:KnownGood` and `docs/technical-notes.md`.

## Invariants

- Never log or print `FName`; use `Mask-Name`.
- Never write when `Missing` or `Bad` is non-empty.
- Never write `IDMan.exe` in place; use `Write-BytesAtomic`.
- Never trust an installer without the Tonec signature; pinned fallbacks also
  need the exact SHA-256.
- No hardcoded version gate; add signatures instead.
- The live licence check is the only success verdict.
- ASCII/no BOM/LF for `.ps1`; CRLF for `.cmd`. Release assets are hashed, so
  they must stay byte-identical to the raw files bootstrap downloads.

## Tests

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\Test-Project.ps1
```

The harness parses syntax, extracts the signature and known-good tables from the
activator via the PowerShell AST, tests helpers and PE parsing on a synthetic
image, checks launcher hygiene, runs PSScriptAnalyzer when present, and runs the
real `-Mode selftest` when a pristine `IDMan.exe.BAK` exists.

## Gotchas

- PowerShell unrolls empty arrays on return; use `return ,$array` when a caller
  reads `.Count`.
- `Set-StrictMode -Version 2.0` is on; uninitialised variables and missing
  properties throw.
- Dates must use `CultureInfo.InvariantCulture` (`MM/dd/yy`).
- `File.Replace` needs same-volume paths; the copy fallback is hash-verified.
- The launcher must initialise `RC` before any `goto :hold`.
- `irm | iex` scripts must not call `exit` unless `$PSCommandPath` is set.
