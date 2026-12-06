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

---

## 3. Patch engine

### Signature discovery

Patch sites are described by byte patterns, not offsets. `??` matches any byte.
`Find-PatternOffsets` converts a pattern to a Latin-1 regex (`[\s\S]` for `??`)
and scans the file bytes as text, so no managed copy of 6.7 MB is needed beyond
the byte array itself.

Each signature declares how many times it must match. A different count means
"not this build" and aborts the run. There are **12 signatures**; the
registration-check signature matches twice. Together they cover **24 bytes**.
Two PE header changes add **2 + 4 = 6 bytes**, for **30 bytes total**.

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

If the live licence check fails after patching, the activator restores the
pristine backup for the same build (stopping IDM first) and reports failure.

---

## 5. Registry handling

Target values:

```
HKCU\Software\DownloadManager\FName                  (string)
HKCU\Software\DownloadManager\LName                  (string, empty)
HKCU\Software\DownloadManager\Registered             (dword 1)
HKCU\Software\DownloadManager\LstCheck               (string "12/31/99")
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

`LstCheck` is a best-effort hint only. It is never part of the success verdict.

---

## 6. Live verification

The final two checks are not simulations:

1. IDM is launched and confirmed to stay running with a window.
2. IDM is asked to close, and `idmvers` is polled for up to 20 seconds.

IDM writes `idmvers = v6.43b20 Full` only when it believes it is registered.
If the string is missing, `Trial`, or anything else, the run fails and the
backup is restored. This prevents a false "REGISTERED" report.

The activator then relaunches IDM through Explorer, so it starts at normal
integrity instead of inheriting the elevated token.

---

## 7. Installer trust

| Source | Checks |
|---|---|
| Official "latest" from the download page | Authenticode `Valid`, subject `CN=Tonec Inc.` |
| Pinned build 20 | Authenticode + exact SHA-256 |
| Archived build 19.2 | Authenticode + exact SHA-256 |

The installer runs with `/skipdlgs`. Non-zero exit codes other than 3010 (reboot
required) fail the install. After installation the activator waits for
`IDMan.exe` to appear, checks the file version is not older than expected, and
requires the patch engine to recognise the result.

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

## 9. Update reality

IDM checks for updates on its own schedule and there is no documented switch to
disable it. The activator cannot prevent an update. It can only:

- offer the newest official build before patching,
- push `LstCheck` forward as an unverified hint,
- detect a replaced binary via `status`,
- refuse to patch an unknown layout.

---

## 10. Verification hashes

| Build | Pristine `IDMan.exe` | Patched result |
|---|---|---|
| 6.43.19.2 | `CD14784A3B8AD439E423083229709CC0881C0B794A8AB6F49C357639336BD1F5` | `BF64852A895952625560D29DFADC77BAFF183DFEEF0AD8FBAA054DFCD8992C07` |
| 6.43.20.2 | `8C7DD0642C2B8D5F3E12E762B718842ED54D26AE1567AD60A02C1B4FE7E8E099` | `7DC3C3428956E33606548468D485B3663BCB732F2AED30B46529DB2FEF88631C` |

`selftest` patches the pristine backup in memory and compares the result with the
expected patched hash.
