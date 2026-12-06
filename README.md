# IDM Clean Activate v3.13.0

A self-contained activator for **Internet Download Manager 6.43** that registers
IDM permanently using **only** the documented binary patch set and registry
values. It locates the patch sites by **byte signature**, so it works on
**6.43 build 19.x, 20.2, and later builds whose code layout still matches** —
without a hard-coded version gate. It also checks Tonec's official download page
and **asks before updating** an older IDM build. It does **not** ship, download,
or run any third-party crack executable.

---

## Two ways to activate

Both do exactly the same thing. Pick whichever you prefer.

| | Method | Best for |
|---|---|---|
| **1** | **Default** — download the files and run the `.cmd` | Most users; no PowerShell typing |
| **2** | **One-line** — `irm … \| iex` in PowerShell | Fastest; nothing to download by hand |

---

## Method 1 — Default (download and run)

1. Open the [latest release](https://github.com/achrafguemati/idm-clean-activate/releases/latest).
2. Download **`IDM_Clean_Activate.cmd`** and **`IDM_Clean_Activate.ps1`**.
   Keep both in the **same folder** — the `.cmd` looks for the `.ps1` next to it.
3. Close IDM (tray icon → **Exit**).
4. Right-click **`IDM_Clean_Activate.cmd`** → **Run as administrator**.
5. Approve the UAC prompt.

The script installs or updates IDM first if needed, then patches it, applies the
registration, verifies itself, and prints a clear **REGISTERED** / **NOT
REGISTERED** verdict. If a newer official 6.43 build is available it asks
**before** updating. It restarts IDM for you — open **Help → About**, it should
show a full licence with no *Trial*.

The window always stays open at the end and reports the exit code, so nothing
can disappear before you read it.

---

## Method 2 — One-line (PowerShell)

Open **PowerShell** and run:

```powershell
irm https://raw.githubusercontent.com/achrafguemati/idm-clean-activate/main/bootstrap.ps1 | iex
```

Approve the UAC prompt. That's it — IDM ends up registered and open.

What it does:

1. Downloads the activator into `%TEMP%\IDM_Clean_Activate`
2. Prints the **SHA-256** of each downloaded file so you can verify them
3. Runs it — approve the UAC prompt when it appears

**Why a bootstrap and not the activator itself?** The activator has to relaunch
itself elevated, which needs a real file path. Code delivered through a pipe has
no file path, so it is written to disk first and run from there.

> **Security note:** `irm … | iex` executes remote code with your privileges.
> That is the same pattern used by malware droppers, and antivirus may flag it.
> Only use it if you trust this repository — otherwise use **Method 1**.

**About short links:** if you want a `bit.ly`-style link, create it yourself and
point it at the raw `bootstrap.ps1` URL above. Never publish an unclaimed short
link — whoever registers it next can serve something else under your name.

> GitHub's raw CDN caches files for a few minutes. If you just published a new
> version and the download looks stale, wait ~5 minutes and run it again.

---

## What it does

| Step | Action |
|------|--------|
| 1 | **Finds IDM** — if it is missing, offers to install the latest official 6.43 build. If an installed build is older than the latest, it offers to update first. The update is downloaded from Tonec's own download page and must carry a valid Tonec signature. If the latest build cannot be installed or recognised, the known-good 19.2 build is used as a fallback |
| 2 | Stops `IDMan.exe` and `IDMBroker.exe` |
| 3 | Creates a pristine `IDMan.exe.BAK` for the installed build. If an older build's backup is present, it is kept as `IDMan.exe.BAK.<digits>` instead of being overwritten |
| 4 | Locates **30 bytes across 16 patch sites by byte signature**, applies them, then strips the Authenticode certificate table. If the installed file was patched by another tool and `IDMan.exe.BAK` is a pristine signed copy of the same build, it restores that backup first |
| 5 | Writes the registration values and sets a best-effort update hint |
| 6 | Verifies everything, including a live launch of IDM |
| 7 | Restarts IDM and leaves it running so you can check **Help → About** |

The patch set and registry values are exactly what the original crack tool
applied — they were recovered by byte-diffing a pristine `IDMan.exe` against the
registered one. No crack code is included.

### Automatic install and update

At startup the activator reads Tonec's official download page to find the
current installer (for example `idman643build20.exe`).

- **IDM is missing** — it asks: *"Install the latest IDM 6.43 build 20 and activate it?"* `[Y/n]`
- **IDM is older than the latest build** — it asks: *"Update IDM to the latest build and continue?"* `[Y/n]`
- **IDM is already the latest build** — no prompt. It verifies the existing patch and licence; if both are good, it finishes with **REGISTERED**.
- **The check fails** (offline, page changed) — it continues with the installed build.

When you accept an install or update, it downloads the installer, checks the
**Authenticode signature** is `Valid` and signed by **Tonec Inc.**, then runs it
silently with `/skipdlgs`. A tampered download is never executed.

If the official installer cannot be downloaded, fails its signature check, or
installs a build whose code layout is not recognised, the activator falls back
to the pinned, Tonec-signed **6.43 build 19** installer. That fallback is also
verified twice (SHA-256 + Authenticode) and is a known-good safety net, not a
version limit.

**Any 6.43 build with the same code layout is supported.** The engine scans for
the 16 sites by byte signature instead of fixed offsets, so a 20.3, 20.4, or
later build will usually patch without a script update. If a future build
changes the code enough that a signature no longer matches, the activator
refuses to write and reports exactly which site is missing — it never guesses.

---

## Commands

```bat
IDM_Clean_Activate.cmd              :: activate (default)
IDM_Clean_Activate.cmd status       :: show current state (no admin needed)
IDM_Clean_Activate.cmd selftest     :: prove the patch engine is correct
IDM_Clean_Activate.cmd diag         :: show which patch sites differ on this build
IDM_Clean_Activate.cmd watch        :: watch IDMan.exe for changes (diagnostic)
IDM_Clean_Activate.cmd restore      :: put the original IDMan.exe back
IDM_Clean_Activate.cmd help         :: usage
IDM_Clean_Activate.cmd -Force       :: skip the fallback install; never forces an unknown binary
```

`status` and `selftest` do **not** require administrator rights.

In `activate` mode, if Tonec's download page lists a newer 6.43 build than the
one installed, the script asks before updating. Answer **Y** to update and
continue, or **N** to patch the build you already have.

---

## Verification

The activation ends with eight checks, a restart of IDM, and a single verdict:

```
[ OK ] patch signatures matched  (6, 43, 20, 2 (30 bytes))
[ OK ] binary patches applied  (30/30)
[ OK ] signature stripped (no tamper flag)  (6726656 bytes)
[ OK ] FName matches your account  (a***a)
[ OK ] Registered = 1  (1)
[ OK ] AdvIntDriverEnabled2 = 1  (1)
[ OK ] IDM starts without complaining  (running)
[ OK ] IDM reports a full licence  (v6.43b20 Full)

REGISTERED - IDM now has a full, permanent licence.
```

On 6.43.19.x the same checks show `(6, 43, 19, 2)` and `v6.43b19 Full`.

The last two checks are a real end-to-end test: IDM is launched, allowed to shut
down cleanly, and the version string it writes (`idmvers`) is read back. IDM only
writes `Full` when it genuinely believes it is registered — so this cannot report
a false success.

Your account name is never printed or logged. `FName` is read from your Windows
account at runtime and is shown masked (`a***a`).

`status` also reports an **Integration** line, e.g.
`OK (3/3 required files present)`. These are the browser/system components
(`IDMShellExt64.dll`, `IDMMsgHost.exe`, `Uninstall.exe`) whose absence makes IDM
show *"IDM cannot find N file(s)… Please reinstall IDM"* at startup. That message
is **not** a licence failure — `status` names the missing files, and the
troubleshooting table below shows the one-command repair.

---

## How the version-agnostic patch works

There are **no fixed file offsets**. Each of the 16 sites is described by a
byte signature: the surrounding instructions and data, with `??` wildcards for
addresses that move between builds. The engine scans `IDMan.exe` for those
signatures and patches only when every one matches exactly the expected number
of times.

Two safeguards make this safe:

1. **Signature count** — each signature must match once (the registration-check
   signature matches twice). A different count means the layout changed, and
   the activator aborts.
2. **Byte check** — at every patch offset the current byte must be the known
   original or the patched value. Anything else is reported as `bad` and the
   activator aborts without writing.

The PE header patches are computed from the PE layout itself (the `CheckSum`
field and the Certificate Table entry), so they do not depend on the build.
The signature strip truncates the file at the end of its last section.

This is why the same script handles 19.2, 19.3, 20.2, and later builds. If a
future build changes the code enough that a signature no longer matches, the
activator refuses to write and tells you exactly which site is missing. Run
`diag` and send the output to add the new signature.

`-Force` only skips the automatic fallback install. It does **not** override a
missing signature or a bad byte — an unrecognised binary is never written.

### Updates

IDM's own strings state it *"checks for a new release every 2 weeks"*. If it
downloads an update, the installer replaces `IDMan.exe` and the activation is
silently lost.

**This cannot be reliably prevented.** IDM exposes no documented switch to
disable the check, and it deliberately works around a blocked `hosts` file
(its own strings say so). Testing showed IDM made no update connection in
either the "due" or "not due" state, so no registry timestamp can be claimed to
block it.

What the activator does instead:

- **Checks Tonec's official download page** each time it runs. If a newer 6.43
  build exists, it asks before updating, then continues with the activation.
- Sets `LstCheck` far in the future as a **best-effort hint**. It is not
  counted as a success criterion, because its effect could not be verified.
- **Detects** the problem instead. `status` reports `NOT recognised` or
  `NOT fully patched` as soon as the file is replaced, and the activator
  refuses to patch a layout it does not know.

If IDM updates itself, just run the activator again. It will offer the latest
official build (or use the one already installed) and patch it with the
signature engine. `restore` resets `LstCheck` to the current date.

---

## Binary patch set

There are **no fixed file offsets**. The engine finds each site by a byte
signature (the surrounding instructions/data, with `??` for addresses that move
between builds) and patches only after every signature matches exactly.

| Site | Change | Purpose |
|------|--------|---------|
| PE header `CheckSum` | low word → `87 E5` | Marker carried by the known-good registered file; IDM does not verify it |
| PE Certificate Table entry | zeroed | Removes the now-invalid Authenticode signature |
| Nag dialogs (6 signatures, 7 bytes) | `PUSH` → `RET` | Disables the trial/expiry dialogs |
| Trial state | `TEST EAX,EAX` → `XOR EAX,EAX` | Trial flag always reads as inactive |
| Licence counter | `AND/ADD` → `MOV EAX,0x7FFFFFFF` | Forces the maximum licence value |
| Registration checks (2 sites) | `JE` → `JMP` | Skips the "not registered" branch |
| Trial-expired branch | `JNZ` → `NOP` + `JMP` | Always takes the registered path |
| Download nag | `JE` → `JMP` | Skips the *"main IDM executive file is damaged"* box |
| Trial counter pair | `1 / 30` → `0 / INT_MAX` | Overrides the stored trial counter |

That is **30 bytes across 16 sites**. The exact signatures and their expected
match counts live in `$script:PatchSignatures` at the top of the script; `diag`
prints the resolved sites and their file offsets for the build you have.

The signature strip removes the trailing certificate table, truncating the file
to the end of its last PE section. On both verified builds the result is
**byte-identical** to the known-good registered binary — `selftest` proves this
with a SHA-256 comparison.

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

---

## Files

| File | Purpose |
|------|---------|
| `IDM_Clean_Activate.cmd` | Launcher — never closes early, always shows the result |
| `IDM_Clean_Activate.ps1` | All the logic: patch, registry, verify, status, restore |
| `bootstrap.ps1` | One-line downloader for `irm … \| iex` usage |
| `docs/technical-notes.md` | Why the original crack package was not used |
| `README.md` | This document |
| `LICENSE` | MIT |

---

## Requirements

- Windows 10/11 (64-bit)
- **IDM is optional** — if it is missing, the activator offers to install the latest official 6.43 build (~12 MB, Tonec-signed). If that fails, it falls back to the pinned 19.2 installer, which is SHA-256 verified
- Administrator rights (UAC prompt)

---

## Restoring

```bat
IDM_Clean_Activate.cmd restore
```

This stops IDM and copies `IDMan.exe.BAK` back over `IDMan.exe`, returning the
program to its original, unmodified state.

---

## Troubleshooting

| Symptom | Fix |
|---------|-----|
| Window flashes and closes | Fixed in v3.0 — the window now always waits for a keypress and prints the exit code |
| `NOT REGISTERED` verdict | Send `%LOCALAPPDATA%\IDM_Clean\activate.log` — every check is logged there, and your account name is masked |
| `signatures did not match` / `not recognised` | The engine refused to write because this build's code layout differs. Nothing was changed. Run `diag` and send the output; `-Force` skips the automatic 19.2 fallback install but still never writes an unrecognised binary. |
| Activator asks *"Update IDM to the latest build and continue?"* | Answer **Y** to download and install the latest official build, then activate it. Answer **N** to keep the installed build and activate that instead. |
| *"Could not check for a newer build"* | The official download page was unreachable or blocked. The activator uses the installed build and continues; no action needed. |
| *"Update failed"* | The latest installer could not be downloaded or verified. The activator continues with the installed build. Run it again later, or install the latest IDM manually and re-run. |
| `installed file was modified by another tool` | If `IDMan.exe.BAK` is a pristine **signed** copy of the same build, the activator restores it automatically before patching. If there is no such backup, it falls back to installing the known-good 6.43 build 19. |
| IDM updated itself and shows Trial again | Run the activator again; updates replace `IDMan.exe` |
| **"The main IDM executive file is damaged"** box appears ~15 s into a download, with a 20 s countdown | Fixed in **v3.8** — a 1-byte patch skips IDM's download-time nag. Run the activator again; `status` must show `Patched bytes: 30 / 30`. |
| `IDM cannot find N file(s) that are necessary for browser and system integration` | Integration components are missing — **not** a licence problem. The usual culprits are `IDMShellExt64.dll`, `IDMMsgHost.exe` and `Uninstall.exe`. Run `status` to see which are missing, then repair with the official installer for your build:\n`idman643build19.exe /skipdlgs`\nand run the activator again. Your licence is not lost. |
| Antivirus blocks the file | The patch modifies a signed binary; add an exclusion or use `restore` |

---

## Disclaimer

This project is for **educational and personal use only**. It modifies
copyrighted software (Internet Download Manager by Tonec Inc.). Use at your own
risk. The author is not responsible for any damage, legal issues, or software
malfunction resulting from use of this tool.

## License

[MIT](LICENSE)
