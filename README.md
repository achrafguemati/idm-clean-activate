# IDM Clean Activate v3.10.0

A self-contained activator for **Internet Download Manager 6.43** that registers
IDM permanently using **only** the documented binary patch set and registry
values. It does **not** ship, download, or run any third-party crack executable.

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

The script installs IDM first if it is missing, then patches it, applies the
registration, verifies itself, and prints a clear **REGISTERED** / **NOT
REGISTERED** verdict. It restarts IDM for you — open **Help → About**, it should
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
| 1 | **Finds IDM** — if it is missing or not a supported build, downloads and installs the genuine, Tonec-signed 6.43 build 19 installer first |
| 2 | Stops `IDMan.exe` and `IDMBroker.exe` |
| 3 | Creates `IDMan.exe.BAK` (a pristine backup) on first run |
| 4 | Applies **30 bytes** across **16 patch sites**, then strips the Authenticode certificate table. If the installed file was patched by another tool and `IDMan.exe.BAK` is a pristine signed copy, it restores that backup first |
| 5 | Writes the registration values and sets a best-effort update hint |
| 6 | Verifies everything, including a live launch of IDM |
| 7 | Restarts IDM and leaves it running so you can check **Help → About** |

The patch set and registry values are exactly what the original crack tool
applied — they were recovered by byte-diffing a pristine `IDMan.exe` against the
registered one. No crack code is included.

### Automatic IDM installation

The official IDM download page now ships **6.43 build 20**, which this patch set
does not support. If IDM is missing (or an older/unsupported build is present),
the activator downloads the genuine **6.43 build 19** installer from a pinned
Internet Archive snapshot, then:

1. Checks its **SHA-256** (`AB5770…376B`).
2. Checks the **Authenticode signature** is `Valid` and signed by **Tonec Inc.**
3. Runs it silently with `/skipdlgs`.
4. Re-detects IDM and continues with the normal activation.

A tampered or substituted download fails the hash check and is never executed.
If a **newer** build (e.g. 6.43 build 20) is already installed, the 19.x
installer may refuse to downgrade — uninstall the newer build first, then run
the activator again.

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
IDM_Clean_Activate.cmd -Force       :: patch a non-standard IDM build
```

`status` and `selftest` do **not** require administrator rights.

---

## Verification

The activation ends with eight checks, a restart of IDM, and a single verdict:

```
[ OK ] IDM build is supported  (6, 43, 19, 2)
[ OK ] binary patches applied  (30/30)
[ OK ] signature stripped (no tamper flag)  (6724096 bytes)
[ OK ] FName matches your account  (a***a)
[ OK ] Registered = 1  (1)
[ OK ] AdvIntDriverEnabled2 = 1  (1)
[ OK ] IDM starts without complaining  (running)
[ OK ] IDM reports a full licence  (v6.43b19 Full)

REGISTERED - IDM now has a full, permanent licence.
```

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

## Version guard and updates

**The patch offsets are tied to one build.** Applying them to any other build
would corrupt `IDMan.exe`, so the script refuses to run unless the file reports
`6.43.19.x`.

Two independent safeguards enforce this:

1. **Build check** — `IDMan.exe` must report `6, 43, 19, ...`.
2. **Byte check** — every one of the 16 patch sites must contain a byte the
   script recognises (the original, a known build-specific variant, or the
   patched value). If even one site is unfamiliar, it aborts without writing.

Sub-revision **19.3** is supported: its PE checksum field holds `E2 8E` instead
of `5B FE`, and that variant is accepted. The checksum is a marker only — IDM
does not verify it (the known-good patched file's value does not even match a
real checksum recomputation), so it is normalised to `87 E5`.

`-Force` bypasses both. Only use it if you have re-verified the offsets against
the new build yourself.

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

- Sets `LstCheck` far in the future as a **best-effort hint**. It is not
  counted as a success criterion, because its effect could not be verified.
- **Detects** the problem instead. `status` reports `NOT supported` or
  `NOT fully patched` as soon as the file is replaced, and the activator
  refuses to patch a build it does not know.

If IDM updates, just run the activator again. `restore` resets `LstCheck` to the
current date.

> **Do not press "Check for Update"** in `Help → About`. That button downloads
> the official installer, which replaces the patched `IDMan.exe` and undoes the
> activation. If you pressed it by accident, just run the activator again.

---

## Binary patch set

Offsets are relative to the start of the file. Each entry is *original → patched*.

| Offset | Original | Patched | Purpose |
|--------|----------|---------|---------|
| `0x000158`–`0x000159` | `5B FE` | `87 E5` | PE header `CheckSum` marker; revision 19.3 ships `E2 8E` (accepted) |
| `0x000199`–`0x00019D` | `9A 66 00 70 29` | `00 00 00 00 00` | Clear trial state |
| `0x0002D53D` | `85` | `33` | `XOR EAX, EAX` |
| `0x0004C4F0`–`0x0004C4F5` | `83 E0 0F 83 C0 0F` | `B8 FF FF FF 7F 90` | Force trial flag |
| `0x000545B8` | `74` | `EB` | `JE` → `JMP` |
| `0x00074C20` | `6A` | `C3` | `PUSH` → `RET` |
| `0x000756C0` | `6A` | `C3` | `PUSH` → `RET` |
| `0x0007B9D0` | `6A` | `C3` | `PUSH` → `RET` |
| `0x0007C820` | `6A` | `C3` | `PUSH` → `RET` |
| `0x00083440` | `6A` | `C3` | `PUSH` → `RET` |
| `0x00084240` | `55` | `C3` | `PUSH EBP` → `RET` |
| `0x0009184C`–`0x0009184D` | `0F 85` | `90 E9` | `JNZ` → `NOP` + `JMP` |
| `0x0009ACCF` | `74` | `EB` | `JE` → `JMP` — skips the *"main IDM executive file is damaged"* download nag |
| `0x000F813E` | `74` | `EB` | `JE` → `JMP` |
| `0x00132AD0` | `6A` | `C3` | `PUSH` → `RET` |
| `0x003F6724`, `0x003F6728`–`0x003F672B` | `01`, `1E 00 00 00` | `00`, `FF FF FF 7F` | Override trial counter |

The signature strip removes the trailing certificate table, truncating the file
to the end of its last PE section. The result is **byte-identical** to the
known-good registered binary — `selftest` proves this with a SHA-256 comparison.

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
- **IDM is optional** — if it is missing, the activator downloads and installs the genuine 6.43 build 19 installer (~12 MB, Tonec-signed, SHA-256 verified)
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
| `NOT supported` build | Fixed in **v3.10** — the activator now downloads and installs the supported 6.43 build 19 automatically. If a **newer** build (e.g. 6.43 build 20) is installed, the installer may refuse to downgrade; uninstall it first, then run the activator. |
| `only 28/30 patch sites match` / `installed file was modified by another tool` | Fixed in **v3.9** — the activator now accepts the 19.3 checksum variant and, when `IDMan.exe.BAK` is a pristine **signed** copy, restores it automatically before patching. If the backup is missing, run the activator again; it will install the supported build first. |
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
