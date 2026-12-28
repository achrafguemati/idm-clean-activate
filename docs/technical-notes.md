# Technical notes

This document explains why the original crack package was not used, how the
current activator works internally, and what each safety check guarantees. The
malicious files are **not** included in this repository.

---

## 1. Why the original crack package was not used

### `IDM_6.4x_Crack_v19.7.exe`

SHA-256: `41724793474EAEBA68AA74980F1530AE0EE55C4583E5EF9D47E6FF44029512CD`

- It is an EXE binder, not an IDM patcher.
- Its `.rsrc` section contains a 5.3 MB encrypted payload and the PDB path of an
  "exe-binder" project.
- It beacons to `dash.zintrack.com` (`/api/v1/register`) with an embedded token.
- It carries a fake self-signed certificate with `CN=VLG9.xyz.google.com`.
- Windows Defender detects it as `HackTool:Win32/Crack!MTB`.
- The bundled readme tells you to install StartAllBack and disable Defender.

### `IDM_6.4x_Crack_v20.6.exe`

SHA-256: `BCB21F1B4B14892370D2E935BCDB20FEAE7FF36D8D7EAB8BF24A72EF43B01F89`

- Unsigned and packed (`.dosx` / `.fish` sections, 7.9 entropy).
- Drops a VBS file into `%TEMP%` (Defender previously logged `CRK_UPDT_*.vbs`).
- It is not needed.

The v20.6 package is deliberately **not shipped or downloaded** by this project.
Only the technique was recovered: the exact bytes the patcher changes, verified
by diffing a pristine `IDMan.exe` against the registered one.

---

## 2. Current design

The activator is a single PowerShell script with one launcher:

| File | Role |
|---|---|
| `IDM_Clean_Activate.ps1` | All logic and the patch engine |
| `IDM_Clean_Activate.cmd` | Starts PowerShell, waits, reports the exit code |
| `bootstrap.ps1` | Pins a commit and downloads both files for `irm ... \| iex` |
| `diag.ps1` / `watch.ps1` | Read-only remote helpers |

There is no `freeze.ps1`, no base64 payload, no embedded crack executable and no
CLSID locking. Activation is a binary patch plus registry values.

### Modes

| Mode | Writes? | Admin? | Purpose |
|---|---|---|---|
| `activate` | yes | yes | Install/update if needed, patch, register, verify |
| `preview` | no | no | Show the exact patch and registry plan |
| `status` | no | no | Report the current state |
| `restore` | yes | yes | Restore `IDMan.exe` and saved registry values |
| `selftest` | no | no | Prove the engine reproduces known-good hashes |
| `diag` | no | no | Full diagnostic report for support |
| `watch` | no | no | Print every change to `IDMan.exe` |

### Optional About-window button

`IDM_Clean_Update.cmd` is an opt-in desktop entry point. It runs `status`; when
that fails it runs `activate` (which installs IDM if missing) and checks again.
Only after the check passes does it start `IDM_Clean_About.ps1` hidden.

The helper uses Win32 window APIs, not code injection:

| Fact | Value |
|---|---|
| Help → About menu command | `32786` |
| About window class | `#32770` |
| Native button | control `1161`, `Check for &Update` |
| About template | built in memory with `DialogBoxIndirectParamW`, not an `RT_DIALOG` resource |

It posts `32786`, waits for the visible About dialog, hides control `1161` with
`ShowWindow`, creates a standard `Button` at the same client rectangle with
`CreateWindowEx`, subclasses that button with `SetWindowLongPtr` to catch mouse,
Space and Enter, and restores `1161` in a `finally` block. No byte of
`IDMan.exe` is written, no DLL is loaded into IDM, and no process stays behind
after the About window closes.

Limits:

- Only the About window opened by the helper has the replacement button.
  Opening **Help → About** directly still shows IDM's original button.
- The helper must run at the same integrity level as IDM. An elevated IDM needs
  an elevated helper; a normal IDM works with a normal user.
- If the helper is killed, the native button is simply shown again the next time
  About is opened.
- This is a UI convenience, not a security boundary. The activator's signature,
  byte-validation, atomic-write and live-licence checks remain the only things
  that decide whether a patch is applied.

---

## 3. Patch engine

### Signature discovery

Patch sites are described by byte patterns, not offsets. `??` matches any byte.
`Find-PatternOffsets` converts a pattern to a Latin-1 regex (`[\s\S]` for `??`)
and scans the file bytes as text, so no managed copy of 6.7 MB is needed beyond
the byte array itself.

Each signature declares how many times it must match. A different count means
"not this build" and aborts the run. There are **13 required signatures**; the
registration-check signature matches twice. Together they cover **27 bytes**.
Two PE header changes add **2 + 4 = 6 bytes**, for **33 bytes total**. The
automatic-update timer helper patch (section 9) is one of those required
signatures.

Build 6.43.21.9 carries one additional **optional** signature,
`registration check 21.9` (one byte, `JE` -> `JMP` at RVA `0x9181E`, offset 39 of
its pattern). It is patched only when its exact pattern is present; a missing
optional signature does not trigger the refusal path. Builds with that site need
34 bytes. The optional signature has a matching `PatchedPattern` so a patched
21.9 file still validates on re-runs and during `status`.

### Patch plan

`Get-PatchPlan` produces, for a given byte array:

- `Entries` — every byte patch (`Off`, `Orig`, `New`, `Site`)
- `Missing` — signatures that did not match exactly
- `Bad` — sites whose current byte is neither original nor patched
- `Total` — number of byte patches
- `PeInfo` — parsed header information

Plans are cached by SHA-256, so repeated calls during one run do not rescan.

### Refusal rules

Nothing is written unless `Missing` and `Bad` are both empty. If a byte at a
site is unexpected, `Invoke-PatchBytes` throws before writing. This is the
property that makes an unknown future build safe: the engine cannot half-apply a
patch set it does not understand.

### PE handling

`Get-PeInfo` validates:

- `MZ` and `PE\0\0` signatures
- section count (1–96)
- optional-header size and magic (`PE32` / `PE32+`)
- that every section's raw data lies inside the file

It then computes:

- the end of the last section (`End`)
- the `CheckSum` field offset (`OptionalHeader + 0x40`)
- the Certificate Table data-directory entry offset (PE32 `+0x60 + 4*8`,
  PE32+ `+0x70 + 4*8`)

The checksum low word is set to `87 E5`, the value carried by the known-good
registered files. The certificate entry is zeroed, and the file is truncated at
`End`, removing the trailing certificate table. All eight certificate-entry bytes
end up zero; on current builds only four are non-zero, so the plan includes them
explicitly and adds any other non-zero byte defensively.

### Atomic write

`Write-BytesAtomic`:

1. Creates a sibling temporary file with `CreateNew`.
2. Writes the bytes, flushes them to disk, and verifies size and SHA-256.
3. Replaces the destination with `File.Replace` (or `Move` when the destination
   does not exist), retrying briefly if IDM still holds a lock.
4. Falls back to a hash-verified copy only if replace is unsupported.
5. Re-reads the destination and compares its SHA-256 with the intended bytes.

A crash can never leave a truncated `IDMan.exe`.

---

## 4. Backups and rollback

`IDMan.exe.BAK` is only ever created from a file that is:

- signed with a `Valid` Authenticode status, and
- fully recognised by the patch engine with every site at its original byte.

A patched file has no signature, so this is a strong test for "pristine". When a
different build is installed, the old backup is archived as
`IDMan.exe.BAK.<digits>` rather than overwritten.

If the live check fails after patching, the activator restores the usable
last-good build (or the pristine backup for the same build), stopping IDM first,
and reports failure.

---

## 5. Registry handling

Target values:

```
HKCU\Software\DownloadManager\FName                  (string)
HKCU\Software\DownloadManager\LName                  (string, empty)
HKCU\Software\DownloadManager\Registered             (dword 1)
HKCU\Software\DownloadManager\LstCheck               (string "12/31/2099")
HKCU\Software\DownloadManager\idmvers                (removed)
HKCU\Software\DownloadManager\Serial                 (removed)
HKLM\SOFTWARE\Wow6432Node\Internet Download Manager\AdvIntDriverEnabled2 (dword 1)
```

Before the first change, `Save-RegBackup` writes
`%LOCALAPPDATA%\IDM_Clean\registry-backup.json`. Missing values are recorded as
`Exists=false`, so `restore` can delete values that were not there before.
`restore` deletes the backup only after every value was written successfully.

`Save-RegBackup` refuses to create a snapshot when the registry already matches
the activator's own output (no `Serial`, `Registered=1`, `FName` equals the
current account, empty `LName`, `AdvIntDriverEnabled2=1`). Such a snapshot would
pretend to be the original state while actually containing the activated state.
`Test-ActivationState` implements that check. `LstCheck` and `idmvers` are not
part of the fingerprint because IDM updates them itself.

`LstCheck` is a best-effort hint only. It is never part of the success verdict,
and it is not what stops IDM's automatic update check; the binary patch in
section 9 disables that check, while manual checks stay separate.

---

## 6. Live verification

The final three checks are not simulations:

1. IDM is launched and observed for up to 30 seconds. Visible top-level windows
   are enumerated with Win32 `EnumWindows` (`WindowProbe`), not
   `Process.MainWindowHandle`, because the Registration dialog and main window
   are both `#32770` windows.
2. On 6.43.21.9's first launch after activation rewrote the registry values,
   IDM shows its informational "registry keys had been damaged" notice (title
   `Intenet Download Manager`, IDM's own typo) before the main window. The live
   check finds the notice's `OK` button and posts `BM_CLICK` to dismiss it, then
   continues waiting.
3. Only the normal `Internet Download Manager ...` window satisfies startup. A
   visible window whose title contains `Registration` fails the run. Once the
   main window appears, observation continues for 12 seconds to catch a late
   Registration dialog.
4. IDM is asked to close, and `idmvers` is polled for up to 20 seconds.

IDM writes `idmvers = v6.43b21 Full` only when it believes it is registered.
If the string is missing, `Trial`, or anything else, the run fails and the
last-good or pristine backup is restored. This prevents a false "REGISTERED"
report.

The activator then relaunches IDM through Explorer, so it starts at normal
integrity instead of inheriting the elevated token.

---

## 7. Installer trust

| Source | Checks |
|---|---|
| Official "latest" from the download page | Authenticode `Valid`, subject `CN=Tonec Inc.` |
| Last working build saved on this PC | SHA-256 + fully patched image + recorded version |
| Pinned build 20 | Authenticode + exact SHA-256 |
| Archived build 19.2 | Authenticode + exact SHA-256 |

The download page is parsed for any installer named `idmanNNbuildNN.exe`, not
just `idman643buildNN.exe`. The numeric prefix is split into major and minor
(`643` → 6.43, `74` → 7.4, `704` → 7.04), so future major versions are
discovered without a hardcoded 6.43 gate. The newest full release found on the
page is tried first; unrelated links and malformed names are ignored.

The installer runs with `/skipdlgs`. Non-zero exit codes other than 3010 (reboot
required) fail the install. After installation the activator waits for
`IDMan.exe` to appear, checks the file version is not older than expected, and
requires the patch engine to recognise the result.

After every fully successful activation the final patched `IDMan.exe` is saved
under `%LOCALAPPDATA%\IDM_Clean\last-good\` with a JSON record of its version and
SHA-256. A saved file is only used if the hash, version and all applicable patch
bytes (33, or 34 on 6.43.21.9) still validate. A cached file whose hash is in
`KnownPatched` is accepted even when it matches the file from the failed live
check. If a newly installed build is unsupported or fails its live check, the
activator restores this local last-good build before trying the pinned
known-good installers. The local restore needs no network access.

---

## 8. Logging and privacy

Log file:

```
%LOCALAPPDATA%\IDM_Clean\activate.log
```

It is rotated to `activate.log.1` when it exceeds 1 MB. Each run writes a header
with version, mode, OS, PowerShell version, admin state and bitness.

`FName` is read from the environment at runtime and written to the registry. It
is **never** printed or logged in clear text: every display path uses
`Mask-Name`, which keeps the first and last characters (`a***a`).

---

## 9. Update checks

IDM's automatic update check is controlled by a timer. At startup (and from the
other arming site), a small helper reads `LastCheckQU`; if the value is missing
or more than 6 days old it returns 1 and the caller arms timer 5 for a background
update check. Since build 21:

- the helper is at `0x459f30` (build 20: `0x4574b0`), called from two places
  that arm timer 5;
- the manual **Help → Check for updates** command (`0x8013`) goes through
  handler `0x47a5c0 → CheckUpdate(bl=0)`, a separate path with its own dialog;
- the automatic path arrives via timer 5 → `CheckUpdate(bl=1)`, which stays
  silent when no newer release exists and can show the update notice when one
  does.

The activator's automatic-update signature matches the helper entry and overwrites its
prologue (`PUSH EBP; MOV EBP,ESP` = `55 8B EC`) with `XOR EAX,EAX; RET`
(`33 C0 C3`). The helper therefore always returns 0, timer 5 is never armed,
and the automatic update check/notice never runs. Manual **Help → Check for
updates** does not call this helper and keeps working (tested on build 21:
it reports "You are using the latest version" and can show the update dialog
when a newer release exists). The patch is applied to the installed binary on
every activation, so the block returns after IDM restarts.

Earlier measurement on 6.43 build 20 (2026-12-06) showed IDM contacted
`67.18.60.145:443` even with `LstCheck=12/31/2099`, `CheckUpdtVM=0` and
`LastCheckQU` pushed forward, which is why this is done as a code patch rather
than a registry value. A firewall rule or `hosts` entry is still deliberately
**not** used: it breaks manual checks and adds a *"Permission denied"* popup.

Updates are not blocked by this patch. On every normal activation the activator
discovers the newest official installer from Tonec's page — including future
major versions such as 7.4 — and tries it first. If a future build changes the
helper or any other signature, the patch engine reports the missing signature
and never writes to an unknown layout. The fallback order is:

1. newest official build from Tonec's page;
2. the last build that activated with a full licence on this PC;
3. the pinned verified build 20, then archived build 19.2.

A missing online check, `-NoUpdate` or `-NoNetwork` does not prevent a local
last-good restore; only the pinned installer fallback needs the network. There
is no hardcoded 6.43 version gate: the page parser accepts any
`idmanNNbuildNN.exe` name, and only the byte signatures decide whether a build
can be patched.

---

## 10. Verification hashes

| Build | Pristine `IDMan.exe` | Patched result |
|---|---|---|
| 6.43.19.2 | `CD14784A3B8AD439E423083229709CC0881C0B794A8AB6F49C357639336BD1F5` | `7E5B7D79E2BF3B7983C2AB08644CE9B08F483183258F2557E06D14A797AD07CF` |
| 6.43.20.2 | `8C7DD0642C2B8D5F3E12E762B718842ED54D26AE1567AD60A02C1B4FE7E8E099` | `A7F659D387BD7565FD973A94BDBFCDA0474B68632B1804DB5E6365BEE60B62DB` |
| 6.43.21.8 | `B5D1156CF5C2503BC87FC8A43A9BA9D87ADB21FE7E00D4FD0839FED14F0601B2` | `07F3406A5A6A72F33D27E74E7D7F9C3A06E802DC80C6E3183BAB52CA871C87BC` |
| 6.43.21.9 | `72611820AB223561F9341B3E5F281B8F8B1E0491DCBDDEEB8F640C8B4C743EB9` | `611DF3AD7381029C6EC164335BFF2DF732D545F42687AD0BE0B08B602B9B26DB` |

`selftest` patches the pristine backup in memory and compares the result with the
expected patched hash.
