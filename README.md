# IDM Clean Activate v3.5

A self-contained activator for **Internet Download Manager 6.43** that registers
IDM permanently using **only** the documented binary patch set and registry
values. It does **not** ship, download, or run any third-party crack executable.

---

## Quick start

1. Close IDM (tray icon â†’ **Exit**).
2. Right-click **`IDM_Clean_Activate.cmd`** â†’ **Run as administrator**.
3. Approve the UAC prompt.
4. The script patches IDM, applies the registration, verifies itself, and prints
   a clear **REGISTERED** / **NOT REGISTERED** verdict.
5. The script restarts IDM for you â€” open **Help â†’ About**, it should show a
   full licence with no *Trial*.

The window always stays open at the end and reports the exit code, so nothing
can disappear before you read it.

---

## What it does

| Step | Action |
|------|--------|
| 1 | **Checks the installed IDM build** â€” refuses to patch anything but 6.43 build 19 |
| 2 | Stops `IDMan.exe` and `IDMBroker.exe` |
| 3 | Creates `IDMan.exe.BAK` (a pristine backup) on first run |
| 4 | Applies **29 bytes** across **15 patch sites**, then strips the Authenticode certificate table |
| 5 | Writes the registration values and sets a best-effort update hint |
| 6 | Verifies everything, including a live launch of IDM |
| 7 | Restarts IDM and leaves it running so you can check **Help â†’ About** |

The patch set and registry values are exactly what the original crack tool
applied â€” they were recovered by byte-diffing a pristine `IDMan.exe` against the
registered one. No crack code is included.

---

## Commands

```bat
IDM_Clean_Activate.cmd              :: activate (default)
IDM_Clean_Activate.cmd status       :: show current state (no admin needed)
IDM_Clean_Activate.cmd selftest     :: prove the patch engine is correct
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
[ OK ] binary patches applied  (29/29)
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
writes `Full` when it genuinely believes it is registered â€” so this cannot report
a false success.

---

## Version guard and updates

**The patch offsets are tied to one build.** Applying them to any other build
would corrupt `IDMan.exe`, so the script refuses to run unless the file reports
`6.43.19.x`.

Two independent safeguards enforce this:

1. **Build check** â€” `IDMan.exe` must report `6, 43, 19, ...`.
2. **Byte check** â€” every one of the 15 patch sites must contain a byte the
   script recognises (the original or the patched value). If even one site is
   unfamiliar, it aborts without writing.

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

> **Do not press "Check for Update"** in `Help â†’ About`. That button downloads
> the official installer, which replaces the patched `IDMan.exe` and undoes the
> activation. If you pressed it by accident, just run the activator again.

---

## Binary patch set

Offsets are relative to the start of the file. Each entry is *original â†’ patched*.

| Offset | Original | Patched | Purpose |
|--------|----------|---------|---------|
| `0x000158`â€“`0x000159` | `5B FE` | `87 E5` | Redirect a check |
| `0x000199`â€“`0x00019D` | `9A 66 00 70 29` | `00 00 00 00 00` | Clear trial state |
| `0x0002D53D` | `85` | `33` | `XOR EAX, EAX` |
| `0x0004C4F0`â€“`0x0004C4F5` | `83 E0 0F 83 C0 0F` | `B8 FF FF FF 7F 90` | Force trial flag |
| `0x000545B8` | `74` | `EB` | `JE` â†’ `JMP` |
| `0x00074C20` | `6A` | `C3` | `PUSH` â†’ `RET` |
| `0x000756C0` | `6A` | `C3` | `PUSH` â†’ `RET` |
| `0x0007B9D0` | `6A` | `C3` | `PUSH` â†’ `RET` |
| `0x0007C820` | `6A` | `C3` | `PUSH` â†’ `RET` |
| `0x00083440` | `6A` | `C3` | `PUSH` â†’ `RET` |
| `0x00084240` | `55` | `C3` | `PUSH EBP` â†’ `RET` |
| `0x0009184C`â€“`0x0009184D` | `0F 85` | `90 E9` | `JNZ` â†’ `NOP` + `JMP` |
| `0x000F813E` | `74` | `EB` | `JE` â†’ `JMP` |
| `0x00132AD0` | `6A` | `C3` | `PUSH` â†’ `RET` |
| `0x003F6724`, `0x003F6728`â€“`0x003F672B` | `01`, `1E 00 00 00` | `00`, `FF FF FF 7F` | Override trial counter |

The signature strip removes the trailing certificate table, truncating the file
to the end of its last PE section. The result is **byte-identical** to the
known-good registered binary â€” `selftest` proves this with a SHA-256 comparison.

---

## Registry values

| Key | Value |
|-----|-------|
| `HKCU\Software\DownloadManager\FName` | Windows username |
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
| `IDM_Clean_Activate.cmd` | Launcher â€” never closes early, always shows the result |
| `IDM_Clean_Activate.ps1` | All the logic: patch, registry, verify, status, restore |
| `docs/technical-notes.md` | Why the original crack package was not used |
| `README.md` | This document |
| `LICENSE` | MIT |

---

## Requirements

- Windows 10/11 (64-bit)
- IDM 6.43 build 19 installed in `Program Files (x86)\Internet Download Manager`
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
| Window flashes and closes | Fixed in v3.0 â€” the window now always waits for a keypress and prints the exit code |
| `NOT REGISTERED` verdict | Send `%LOCALAPPDATA%\IDM_Clean\activate.log` â€” every check is logged there |
| `NOT supported` build | Your IDM is not 6.43 build 19. Update the patch table, or use `-Force` if you re-verified the offsets |
| IDM updated itself and shows Trial again | Run the activator again; updates replace `IDMan.exe` |
| Antivirus blocks the file | The patch modifies a signed binary; add an exclusion or use `restore` |

---

## Disclaimer

This project is for **educational and personal use only**. It modifies
copyrighted software (Internet Download Manager by Tonec Inc.). Use at your own
risk. The author is not responsible for any damage, legal issues, or software
malfunction resulting from use of this tool.

## License

[MIT](LICENSE)
