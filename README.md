# IDM Clean Activate v3.14.0

A self-contained activator for **Internet Download Manager 6.43** that registers
IDM permanently using **only** the documented binary patch set and registry
values. Patch sites are found by **byte signature**, not fixed offsets, so any
6.43 build with a matching code layout works — no hardcoded version gate. It
checks Tonec's official download page and **asks before updating** an older
build. It does **not** ship, download, or run any third-party crack executable.

Nothing is written unless every signature matches exactly. If the layout is
unknown, the activator refuses and says which signature is missing.

---

## Two ways to activate

Both do exactly the same thing. Pick whichever you prefer.

| | Method | Best for |
|---|---|---|
| **1** | Download the `.cmd` + `.ps1` and run the `.cmd` | Most users; no PowerShell typing |
| **2** | One line: `irm ... \| iex` | Fastest; nothing to download by hand |

---

## Method 1 — Download and run (recommended)

1. Open the [latest release](https://github.com/achrafguemati/idm-clean-activate/releases/latest).
2. Download **`IDM_Clean_Activate.cmd`** and **`IDM_Clean_Activate.ps1`**.
   Keep both in the **same folder** — the `.cmd` runs the `.ps1` next to it.
3. Close IDM (tray icon → **Exit**).
4. Right-click **`IDM_Clean_Activate.cmd`** → **Run as administrator**.
5. Approve the UAC prompt.

The script installs or updates IDM first if needed, patches it, applies the
registration, verifies itself live, and prints a clear **REGISTERED** or
**NOT REGISTERED** verdict. It restarts IDM for you — open **Help → About**, it
should show a full licence with no *Trial*.

The window always stays open and reports the exit code, so nothing can
disappear before you read it.

---

## Method 2 — One line (PowerShell)

Open **PowerShell** and run:

```powershell
irm https://raw.githubusercontent.com/achrafguemati/idm-clean-activate/main/bootstrap.ps1 | iex
```

Approve the UAC prompt. That's it — IDM ends up registered and open.

What the bootstrap does:

1. Resolves the current `main` commit and downloads both files from that exact
   revision into `%TEMP%\IDM_Clean_Activate`.
2. Prints the **SHA-256** of each downloaded file.
3. Runs the launcher; approve the UAC prompt when it appears.

**Why a bootstrap instead of piping the activator itself?** The activator has to
relaunch itself elevated, which requires a real file path. Code delivered through
a pipe has no file path, so it is written to disk first and run from there.

> **Security note:** `irm ... | iex` executes remote code with your privileges.
> That is the same pattern used by malware droppers, and antivirus may flag it.
> Only use it if you trust this repository — otherwise use **Method 1** and check
> the released SHA-256 values.

> GitHub's raw CDN caches files for a few minutes. If you just published a new
> version and the download looks stale, wait ~5 minutes and run it again.

---

## What it does

| Step | Action |
|------|--------|
| 1 | **Finds IDM** through `HKCU\Software\DownloadManager\ExePath`, App Paths, uninstall entries, then default folders. If IDM is missing, it offers to install the latest official build. If the installed build is older than the latest, it offers to update first |
| 2 | Stops `IDMan.exe` and `IDMBroker.exe`, with a graceful close then a forced stop |
| 3 | Creates a pristine `IDMan.exe.BAK` for the installed build. An older build's backup is archived as `IDMan.exe.BAK.<digits>` instead of being overwritten |
| 4 | Locates every patch site by byte signature, writes the patched bytes through a temporary file and an atomic replace, then strips the Authenticode certificate table |
| 5 | Saves the current registry values to a JSON backup, then writes the registration values and a best-effort update hint |
| 6 | Verifies the file on disk, the registry, and a real launch of IDM. A failed live licence check automatically restores the pristine backup |
| 7 | Restarts IDM at normal integrity so you can check **Help → About** |

The patch set and registry values are exactly what the original crack tool
applied — recovered by byte-diffing a pristine `IDMan.exe` against the
registered one. No crack code is included.

### Automatic install and update

At startup the activator reads Tonec's official download page to find the
current installer (for example `idman643build20.exe`).

- **IDM is missing** — it asks: *"Install IDM 6.43 build 20 and activate it?"* `[Y/n]`
- **IDM is older than the latest build** — it asks: *"Update IDM to the latest build and continue?"* `[Y/n]`
- **IDM is already the latest build** — no prompt. It verifies the existing patch and licence; if both are good, it finishes with **REGISTERED**.
- **The check fails** (offline, page changed) — it continues with the installed build.

When you accept an install or update, it downloads the installer, checks the
**Authenticode signature** is `Valid` and signed by **Tonec Inc.**, then runs it
silently with `/skipdlgs`. A tampered download is never executed.

If the official installer cannot be downloaded, fails its signature check, or
installs an unrecognised build, the activator falls back to these pinned,
verified installers, in order:

| Fallback | Verification |
|---|---|
| Official 6.43 build 20 | Tonec Authenticode signature (current official URL) |
| Archived 6.43 build 19.2 | SHA-256 `AB577063...` + Tonec Authenticode signature |

The fallback is a safety net, not a version limit. **Any 6.43 build whose code
layout matches is supported** — including later builds. If a future build
changes the code enough that a signature no longer matches, the activator
refuses to write and reports exactly which site is missing; it never guesses.

---

## Commands

```bat
IDM_Clean_Activate.cmd              :: activate (default)
IDM_Clean_Activate.cmd preview      :: show exactly what activate would change
IDM_Clean_Activate.cmd status       :: show current state (no admin needed)
IDM_Clean_Activate.cmd restore      :: restore IDMan.exe and the saved registry values
IDM_Clean_Activate.cmd selftest     :: prove the patch engine reproduces known-good files
IDM_Clean_Activate.cmd diag         :: full diagnostic report
IDM_Clean_Activate.cmd watch        :: watch IDMan.exe for changes (diagnostic)
IDM_Clean_Activate.cmd help         :: usage
```

Useful options:

| Option | Meaning |
|---|---|
| `-Preview` / `-WhatIf` | Same as `preview`: report and write nothing |
| `-NoUpdate` | Skip the online update check |
| `-NoNetwork` | Skip update checks **and** refuse downloads (offline mode) |
| `-Force` | Skip the automatic fallback install; never forces an unknown binary |
| `-IdmPath PATH` | Use a specific `IDMan.exe` or IDM folder |
| `-Seconds N` | Watch duration for `watch` (1–3600, default 120) |

`status`, `preview`, `selftest`, `diag` and `watch` do **not** require
administrator rights. `activate` and `restore` do.

In `activate` mode, if Tonec's page lists a newer 6.43 build than the one
installed, the script asks before updating. Answer **Y** to update and continue,
or **N** to patch the build you already have. When the installed build is
already the latest, it does not prompt at all.

---

## Safety model

| Guard | Behaviour |
|---|---|
| Signature discovery | All 12 signatures must match their exact expected counts |
| Byte validation | Every target byte must be the original or already-patched value |
| Unknown layout | Refuses to write; reports the missing signature and the build version |
| Atomic write | Bytes go to a temp file, are hash-verified, then replace `IDMan.exe` |
| Rollback | A pristine `IDMan.exe.BAK` of the same build is kept |
| Live check | If IDM does not report a full licence, the pristine backup is restored automatically |
| Registry restore | Original values are saved before the first change and restored by `restore` |
| Installer trust | Tonec Authenticode signature, plus SHA-256 for pinned fallbacks |
| Privacy | Your account name is read at runtime and **never printed or logged**; `FName` is shown masked (`a***a`) |

`-Force` only skips the automatic fallback install. It does **not** override a
missing signature or a bad byte — an unrecognised binary is never written.

---

## Verification

Activation ends with a real live check, not a guess:

```text
[ OK ] patch signatures matched  (6.43.20.2 (30 bytes))
[ OK ] binary patches applied  (30/30, known-good hash)
[ OK ] signature stripped (no tamper flag)  (6726656 bytes)
[ OK ] FName matches your account  (a***a)
[ OK ] Registered = 1  (1)
[ OK ] AdvIntDriverEnabled2 = 1  (1)
[ OK ] IDM starts without complaining  (running)
[ OK ] IDM reports a full licence  (v6.43b20 Full)

REGISTERED - IDM now has a full, permanent licence.
```

The last two checks are a real end-to-end test: IDM is launched, allowed to shut
down, and the version string it writes (`idmvers`) is read back. IDM only writes
`Full` when it genuinely believes it is registered, so this cannot report a false
success. If it fails, the pristine backup is restored before the script exits.

`status` also reports an **Integration** line, e.g.
`OK (3/3 required files present)`. These are the browser/system components
(`IDMShellExt64.dll`, `IDMMsgHost.exe`, `Uninstall.exe`) whose absence makes IDM
show *"IDM cannot find N file(s)… Please reinstall IDM"* at startup. That message
is **not** a licence failure — `status` names the missing files, and the
troubleshooting table below shows the repair.

---

## How the version-agnostic patch works

There are **no fixed file offsets**. Each of the 12 signatures describes the
surrounding instructions and data, with `??` wildcards for addresses that move
between builds. The engine scans `IDMan.exe` and patches only when every
signature matches exactly the expected number of times.

Two safeguards make this safe:

1. **Signature count** — each signature must match its expected count (the
   registration-check signature matches twice). A different count means the
   layout changed, and the activator aborts.
2. **Byte check** — at every patch offset the current byte must be the known
   original or the patched value. Anything else is reported as `bad` and the
   activator aborts without writing.

The PE header patches are computed from the PE layout itself (the `CheckSum`
field and the Certificate Table entry), so they do not depend on the build:

- Section bounds are validated before anything is written.
- The file is truncated at the end of its last PE section, which removes the
  now-invalid certificate table.
- On both verified builds the result is **byte-identical** to the known-good
  registered binary — `selftest` proves this with a SHA-256 comparison.

This is why the same script handles 19.2, 20.2, and later builds. If a future
build changes the code enough that a signature no longer matches, run `diag`
and send the output to add the new signature.

---

## Updates

IDM's own strings state it *"checks for a new release every 2 weeks"*. If it
downloads an update, the installer replaces `IDMan.exe` and the activation is
silently lost.

**This cannot be reliably prevented.** IDM exposes no documented switch to
disable the check, and it deliberately works around a blocked `hosts` file (its
own strings say so). Testing showed IDM made no update connection in either the
"due" or "not due" state, so no registry timestamp can be claimed to block it.

What the activator does instead:

- **Checks Tonec's official download page** each time it runs. If a newer 6.43
  build exists, it asks before updating, then continues with the activation.
- Sets `LstCheck` far in the future as a **best-effort hint**. It is not counted
  as a success criterion, because its effect could not be verified.
- **Detects** the problem instead. `status` reports `NOT recognised` or
  `NOT fully patched` as soon as the file is replaced, and the activator
  refuses to patch a layout it does not know.

If IDM updates itself, run the activator again. It will offer the latest official
build (or use the one already installed) and patch it with the signature engine.

---

## Binary patch set

| Site | Change | Purpose |
|------|--------|---------|
| PE header `CheckSum` | low word → `87 E5` | Marker carried by the known-good registered file; IDM does not verify it |
| PE Certificate Table entry | zeroed | Removes the now-invalid Authenticode signature |
| Nag dialogs (6 signatures, 7 locations) | `PUSH` → `RET` | Disables the trial/expiry dialogs |
| Trial state | `TEST EAX,EAX` → `XOR EAX,EAX` | Trial flag always reads as inactive |
| Licence counter | `AND/ADD` → `MOV EAX,0x7FFFFFFF` | Forces the maximum licence value |
| Registration checks (2 locations) | `JE` → `JMP` | Skips the "not registered" branch |
| Trial-expired branch | `JNZ` → `NOP` + `JMP` | Always takes the registered path |
| Download nag | `JE` → `JMP` | Skips the *"main IDM executive file is damaged"* box |
| Trial counter pair | `1 / 30` → `0 / INT_MAX` | Overrides the stored trial counter |

That is **30 bytes**: 24 signature bytes across 12 signatures, plus 6 PE
header bytes. The exact patterns and expected match counts live in
`$script:PatchSignatures` at the top of the script; `diag` prints the resolved
sites and their file offsets for the build you have.

---

## Registry values

| Key | Value |
|-----|-------|
| `HKCU\Software\DownloadManager\FName` | Your Windows account name (never hardcoded) |
| `HKCU\Software\DownloadManager\LName` | *(empty)* |
| `HKCU\Software\DownloadManager\Registered` | `1` |
| `HKCU\Software\DownloadManager\LstCheck` | `12/31/99` (best-effort update hint) |
| `HKLM\SOFTWARE\Wow6432Node\Internet Download Manager\AdvIntDriverEnabled2` | `1` |

`idmvers` and `Serial` are removed so IDM regenerates the version string from the
patched binary.

### Restoring

```bat
IDM_Clean_Activate.cmd restore
```

This stops IDM, verifies and copies `IDMan.exe.BAK` back over `IDMan.exe`, and
restores the registry values saved before the first activation — including
values that did not exist before, which are deleted again. `restore -Preview`
shows the plan without changing anything.

Without a saved registry backup (for example an activation done by an older
version), `restore` removes `idmvers`/`Serial` and resets `LstCheck` to today,
leaving `FName` and `Registered` untouched.

The activator never invents a "pre-activation" snapshot from a registry that
already looks like its own output. If the original values are unknown, it says
so and uses the fallback above instead of claiming a restore it cannot perform.

---

## Files

| File | Purpose |
|------|---------|
| `IDM_Clean_Activate.cmd` | Launcher — never closes early, always shows the result |
| `IDM_Clean_Activate.ps1` | All the logic: install, patch, registry, verify, status, restore |
| `bootstrap.ps1` | One-line downloader for `irm ... \| iex` usage |
| `diag.ps1` | One-line read-only diagnostics runner |
| `watch.ps1` | One-line file-change watcher |
| `tools/Test-Project.ps1` | Offline test harness (syntax, constants, helpers, live selftest) |
| `docs/technical-notes.md` | Threat analysis and implementation details |
| `docs/testing.md` | How to test locally and what CI runs |
| `docs/release.md` | Release checklist and asset hashes |
| `CHANGELOG.md` | Version history |
| `SECURITY.md` | Reporting and threat model |
| `AGENTS.md` | Guide for AI coding agents working on this repo |
| `LICENSE` | MIT |

---

## Requirements

- Windows 10/11 (64-bit) with Windows PowerShell 5.1 or PowerShell 7
- **IDM is optional** — if it is missing, the activator offers to install the
  latest official 6.43 build (~12 MB, Tonec-signed). If that fails it uses the
  pinned fallbacks above
- Administrator rights for `activate` and `restore` (UAC prompt)
- Internet access for install/update; use `-NoNetwork` for a strictly offline run

---

## Troubleshooting

| Symptom | Fix |
|---------|-----|
| Window flashes and closes | The launcher always waits for a keypress and prints the exit code. If it still closes, run the `.ps1` from PowerShell to see the error |
| `NOT REGISTERED` verdict | Send `%LOCALAPPDATA%\IDM_Clean\activate.log`. Every check is logged there and your account name is masked |
| `signatures did not match` / `not recognised` | The engine refused to write because this build's code layout differs. Nothing was changed. Run `diag` and send the output. `-Force` skips the automatic fallback but still never writes an unrecognised binary |
| Activator asks *"Update IDM to the latest build and continue?"* | **Y** downloads and installs the latest official build, then activates it. **N** keeps the installed build and activates that |
| *"Could not check for a newer build"* | The official page was unreachable or blocked. The activator uses the installed build and continues |
| *"Update failed"* | The latest installer could not be downloaded or verified. The activator continues with the installed build. Try again later, or install IDM manually |
| `installed file was modified by another tool` | If `IDMan.exe.BAK` is a pristine **signed** copy of the same build, it is restored automatically before patching. Otherwise the verified fallback installer is used |
| IDM updated itself and shows Trial again | Run the activator again; updates replace `IDMan.exe` |
| **"The main IDM executive file is damaged"** box appears during a download | Run the activator again; `status` must show `Patched bytes: 30 / 30` |
| `IDM cannot find N file(s) that are necessary for browser and system integration` | Not a licence problem. Run `status` to see which files are missing, then repair with the official installer for your build (`idman643build20.exe /skipdlgs`) and run the activator again. Your licence is not lost |
| Antivirus blocks the file | The patch modifies a signed binary. Add an exclusion or use `restore` |

---

## Development

Run the whole offline suite (no admin, never touches the IDM folder):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\Test-Project.ps1
```

It checks syntax, the signature table (12 signatures / 24 bytes + 6 PE bytes),
the known-good hash tables, version handling, PE parsing, launcher hygiene, and
PSScriptAnalyzer when installed. If a pristine `IDMan.exe.BAK` exists it also
runs the real patch-engine selftest.

GitHub Actions runs the same suite on Windows PowerShell 5.1 and PowerShell 7.
See `docs/testing.md` and `docs/release.md`.

---

## Disclaimer

This project is for **educational and personal use only**. It modifies
copyrighted software (Internet Download Manager by Tonec Inc.). Use at your own
risk. The author is not responsible for any damage, legal issues, or software
malfunction resulting from use of this tool.

## License

[MIT](LICENSE)
