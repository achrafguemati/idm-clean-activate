# IDM Clean Activate v3.15.0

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

Both do exactly the same thing. Pick whichever you prefer. There is also an
optional [About-window button](#optional--put-the-update-button-inside-idm) for
later checks.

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

Approve the UAC prompt. That's it — IDM ends up registered and open. For the
About-window button, use the [optional launcher](#optional--put-the-update-button-inside-idm)
instead.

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

## Optional — put the update button inside IDM

IDM's **Help → About** window has a **Check for Update** button. This optional
launcher opens that same About window and replaces only that button, while the
window is open, with one that runs the full status/update flow.

`IDMan.exe` is **not** modified. There is no background process, service,
scheduled task or startup entry. The replacement exists only in the About window
that the launcher opens; close it and IDM's native button is back.

Keep these three files in one folder:

| File | Purpose |
|---|---|
| `IDM_Clean_Update.cmd` | One-click entry point |
| `IDM_Clean_Activate.ps1` | Install, patch, register, verify |
| `IDM_Clean_About.ps1` | Opens About and swaps the button for that window |

Then double-click **`IDM_Clean_Update.cmd`** (or a shortcut to it). What it does
depends on the machine:

| State | What happens |
|---|---|
| **No IDM installed** | Offers to install a verified official 6.43 build, activates it, then opens About |
| **IDM installed, Trial or patch missing** | Repairs the activation, then opens About |
| **Already registered** | Opens About immediately; no UAC prompt |
| **You click the replacement button** | The About window closes and the normal activator console opens with the status/update prompts |
| **You close About** | The native button is restored and the helper exits |

The activator console still does the real work: it checks Tonec's official page,
asks before updating an older build, re-applies the signature patch (33 bytes;
34 on 6.43.21.9), and ends with the live check. If the check fails, it restores
the last-good or pristine build — it never reports a success that IDM does not
confirm.

> If you open **Help → About** directly in IDM, you see IDM's original button.
> The replacement is only in the window opened by `IDM_Clean_Update.cmd`.

Requirements: the three files in the same folder, Windows PowerShell 5.1 or
newer, and the same integrity level as IDM (normal user is fine).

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

At startup the activator reads Tonec's official download page and discovers the
newest installer by its file name (`idmanNNbuildNN.exe`). Discovery is **not
tied to 6.43**: a future `idman74build1.exe` or any other major/minor/build is a
candidate too. It always tries that newest official build first.

- **IDM is missing** — it asks to install the newest official build and activate it. `[Y/n]`
- **IDM is older than the newest build** — it asks: *"Update IDM to the latest build and continue?"* `[Y/n]`
- **IDM is already the newest build** — no prompt. It verifies the existing patch and licence; if both are good, it finishes with **REGISTERED**.
- **The check fails** (offline, page changed) — it continues with the installed build.

When you accept an install or update, it downloads the installer, checks the
**Authenticode signature** is `Valid` and signed by **Tonec Inc.**, then runs it
silently with `/skipdlgs`. A tampered download is never executed.

If the newest build cannot be installed, fails its signature check, or its code
layout is not recognised, the activator restores **the last build that actually
activated with a full licence on this PC**. That build is saved automatically at
`%LOCALAPPDATA%\IDM_Clean\last-good\` after every successful activation. If no
saved build exists, it falls back to the pinned, verified installers:

| Fallback order | Verification |
|---|---|
| Newest official from Tonec's page | Tonec Authenticode signature |
| Last build that worked on this PC | Saved patched `IDMan.exe` + SHA-256 + full-licence activation |
| Official 6.43 build 20 | Tonec Authenticode signature (current official URL) |
| Archived 6.43 build 19.2 | SHA-256 `AB577063...` + Tonec Authenticode signature |

The fallback is a safety net, not a version limit. **Any build whose code layout
matches is supported.** Future major versions are discovered and tried; if the
layout is unknown, the activator never guesses or writes blindly — it restores
the last working build saved on this PC (or the pinned build) and tells you
exactly which build failed and which one was restored.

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
| Signature discovery | All 13 required signatures (plus the optional 6.43.21.9 signature when the build has it) must match their exact expected counts |
| Byte validation | Every target byte must be the original or already-patched value |
| Unknown layout | Refuses to write; reports the missing signature and the build version |
| Atomic write | Bytes go to a temp file, are hash-verified, then replace `IDMan.exe` |
| Rollback | A pristine `IDMan.exe.BAK` of the same build is kept |
| Auto update block | Automatic update checks are disabled by patch; **Help → Check for updates** remains manual and working |
| Live check | If IDM fails to start, shows the Registration dialog, or does not report a full licence, the last-good or pristine backup is restored automatically |
| Registry restore | Original values are saved before the first change and restored by `restore` |
| Installer trust | Tonec Authenticode signature, plus SHA-256 for pinned fallbacks |
| Privacy | Your account name is read at runtime and **never printed or logged**; `FName` is shown masked (`a***a`) |

`-Force` only skips the automatic fallback install. It does **not** override a
missing signature or a bad byte — an unrecognised binary is never written.

---

## Verification

Activation ends with a real live check, not a guess:

```text
[ OK ] patch signatures matched  (6.43.21.9 (34 bytes))
[ OK ] binary patches applied  (34/34, known-good hash)
[ OK ] signature stripped (no tamper flag)  (7233536 bytes)
[ OK ] FName matches your account  (a***a)
[ OK ] Registered = 1  (1)
[ OK ] AdvIntDriverEnabled2 = 1  (1)
[ OK ] IDM starts without complaining  (running)
[ OK ] no registration dialog at startup  (none observed)
[ OK ] IDM reports a full licence  (v6.43b21 Full)

REGISTERED - IDM now has a full, permanent licence.
```

The final three checks are a real end-to-end test: IDM is launched, observed for
up to 30 seconds (12 seconds after the main window appears), allowed to shut
down, and the version string it writes (`idmvers`) is read back. On 6.43.21.9
the first launch after activation rewrites the registry also shows IDM's
informational "registry keys had been damaged" notice (titled `Intenet Download
Manager` — IDM's own typo); the live check dismisses that notice automatically
and fails if a `Registration` dialog appears. IDM only writes `Full` when it
genuinely believes it is registered, so this cannot report a false success. If
it fails, the last-good or pristine backup is restored before the script exits.

`status` also reports an **Integration** line, e.g.
`OK (3/3 required files present)`. These are the browser/system components
(`IDMShellExt64.dll`, `IDMMsgHost.exe`, `Uninstall.exe`) whose absence makes IDM
show *"IDM cannot find N file(s)… Please reinstall IDM"* at startup. That message
is **not** a licence failure — `status` names the missing files, and the
troubleshooting table below shows the repair.

---

## How the version-agnostic patch works

There are **no fixed file offsets**. Each of the 13 required signatures (plus
the optional 6.43.21.9 signature when the build carries it) describes the
surrounding instructions and data, with `??` wildcards for addresses that move
between builds. The engine scans `IDMan.exe` and patches only when every
required signature matches exactly the expected number of times.

Two safeguards make this safe:

1. **Signature count** — each required signature must match its expected count
   (the registration-check signature matches twice). A different count means the
   layout changed, and the activator aborts. The 21.9 registration signature is
   optional: it is skipped when the build does not contain it.
2. **Byte check** — at every patch offset the current byte must be the known
   original or the patched value. Anything else is reported as `bad` and the
   activator aborts without writing.

The PE header patches are computed from the PE layout itself (the `CheckSum`
field and the Certificate Table entry), so they do not depend on the build:

- Section bounds are validated before anything is written.
- The file is truncated at the end of its last PE section, which removes the
  now-invalid certificate table.
- On every verified build the result is **byte-identical** to the known-good
  registered binary — `selftest` proves this with a SHA-256 comparison.

This is why the same script handles 19.2, 20.2, 21.8, 21.9, and later builds. If
a future build changes the code enough that a signature no longer matches, run
`diag` and send the output to add the new signature.

---

## Updates

IDM's own strings state it *"checks for a new release every 2 weeks"*. If it
downloads an update, the installer replaces `IDMan.exe` and the activation is
silently lost.

IDM's own automatic update check is disabled by the activator's binary patch:
the helper that decides whether to arm IDM's automatic update timer is patched to
always return 0, so the automatic check never runs and its *"New version ... is
available"* notice never appears. This is a code patch, not a registry guess, so
it survives IDM restarts and works after a reinstall/re-activation.

What happens on a registered machine:

- **No automatic update checks or notices.** IDM's background timer is never
  armed.
- **Help → Check for updates still works.** It uses a separate command path, so
  you can check manually whenever you choose. If Tonec has a newer build, IDM
  shows its update dialog so you can decide; IDM never installs an update unless
  you accept it.
- **Updates are not blocked.** The next time you activate, the activator tries
  the newest official build first. If a future build's layout is recognised it
  is patched; if not, the activator restores/uses the last 100%-working pinned
  build instead of leaving IDM unactivated.
- `LstCheck` is still recorded far in the future as a **best-effort hint**. It is
  not a success criterion; the binary patch is what disables the automatic check.
- **Refuses unknown layouts safely.** `status` reports `NOT recognised` or
  `NOT fully patched` if `IDMan.exe` is replaced, and the activator never writes
  to a layout it does not recognise.

No firewall rule or `hosts` entry is used: that would break **Help → Check for
updates** and add a *"Permission denied"* popup.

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
| Registration check 21.9 (optional, 1 location) | `JE` → `JMP` | Skips the third registration gate added in 6.43.21.9 |
| Trial-expired branch | `JNZ` → `NOP` + `JMP` | Always takes the registered path |
| Download nag | `JE` → `JMP` | Skips the *"main IDM executive file is damaged"* box |
| Trial counter pair | `1 / 30` → `0 / INT_MAX` | Overrides the stored trial counter |
| Automatic update timer | helper returns 1 → always returns 0 (`XOR EAX,EAX; RET`) | Disables IDM's automatic update check and popup; manual **Help → Check for updates** stays separate and working |

The required patch is **33 bytes**: 27 signature bytes across 13 required
signatures, plus 6 PE header bytes. Builds 6.43.21.9 carry one more optional
registration-gate byte, for **34 bytes** on that build. The exact patterns and
expected match counts live in `$script:PatchSignatures` at the top of the
script; `diag` prints the resolved sites and their file offsets for the build
you have.

---

## Registry values

| Key | Value |
|-----|-------|
| `HKCU\Software\DownloadManager\FName` | Your Windows account name (never hardcoded) |
| `HKCU\Software\DownloadManager\LName` | *(empty)* |
| `HKCU\Software\DownloadManager\Registered` | `1` |
| `HKCU\Software\DownloadManager\LstCheck` | `12/31/2099` (best-effort update hint) |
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
| `IDM_Clean_Update.cmd` | Optional one-click installer/checker that ends in the About window |
| `IDM_Clean_About.ps1` | Optional About-window button replacement; never edits `IDMan.exe` |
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
  newest official IDM build (~12 MB, Tonec-signed). If that fails it restores
  the last working build saved on this PC, then uses the pinned fallbacks above
- Administrator rights for `activate` and `restore` (UAC prompt)
- Internet access for install/update; use `-NoNetwork` for a strictly offline run

---

## Troubleshooting

| Symptom | Fix |
|---------|-----|
| Window flashes and closes | The launcher always waits for a keypress and prints the exit code. If it still closes, run the `.ps1` from PowerShell to see the error |
| `NOT REGISTERED` verdict | Send `%LOCALAPPDATA%\IDM_Clean\activate.log`. Every check is logged there and your account name is masked |
| `signatures did not match` / `not recognised` | The engine refused to write because this build's code layout differs. It automatically restores the last build that worked on this PC, then the pinned known-good build if needed. Run `diag` and send the output to add support for the new layout. `-Force` skips the automatic fallback but still never writes an unrecognised binary |
| Activator asks *"Update IDM to the latest build and continue?"* | **Y** downloads and installs the latest official build, then activates it. **N** keeps the installed build and activates that |
| *"Could not check for a newer build"* | The official page was unreachable or blocked. The activator uses the installed build and continues |
| *"Update failed"* | The newest installer could not be downloaded, verified, or its layout was not recognised. The activator restores the last build that worked on this PC (or the pinned known-good build), then activates it. Try again later if needed |
| `Last good build : none saved yet` | Run the activator successfully once. It saves the working patched build under `%LOCALAPPDATA%\IDM_Clean\last-good\` for future automatic fallback |
| `installed file was modified by another tool` | If `IDMan.exe.BAK` is a pristine **signed** copy of the same build, it is restored automatically before patching. Otherwise the verified fallback installer is used |
| IDM updated itself and shows Trial again | Run the activator again; updates replace `IDMan.exe` |
| **"The main IDM executive file is damaged"** box appears during a download | Run the activator again; `status` must show `Patched bytes: 33 / 33` (`34 / 34` on 6.43.21.9) |
| **Internet Download Manager Registration** appears at every start even though IDM reports a Full licence | Update to the current activator and run it again; build 6.43.21.9 needs the optional 21.9 registration-gate patch |
| `IDM cannot find N file(s) that are necessary for browser and system integration` | Not a licence problem. Run `status` to see which files are missing, then repair with the official installer for your build (`idman643build20.exe /skipdlgs`) and run the activator again. Your licence is not lost |
| Antivirus blocks the file | The patch modifies a signed binary. Add an exclusion or use `restore` |

---

## Development

Run the whole offline suite (no admin, never touches the IDM folder):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\Test-Project.ps1
```

It checks syntax, the signature table (13 required signatures / 27 bytes + 6 PE
bytes, plus the optional 21.9 byte), the known-good hash tables, version
handling, PE parsing, launcher hygiene, and PSScriptAnalyzer when installed. If
a pristine `IDMan.exe.BAK` exists it also runs the real patch-engine selftest.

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
