# Technical notes

This document explains why the original crack package was not used and what the batch verifies. The malicious files are **not** included in this repository.

## Why the original crack package was not used

### `IDM_6.4x_Crack_v19.7.exe`

SHA256: `41724793474EAEBA68AA74980F1530AE0EE55C4583E5EF9D47E6FF44029512CD`

- It is an EXE binder, not an IDM patcher.
- Its `.rsrc` section contains a 5.3 MB encrypted payload and the PDB path of an "exe-binder" project.
- It beacons to `dash.zintrack.com` (`/api/v1/register`) with an embedded token.
- It carries a fake self-signed certificate with `CN=VLG9.xyz.google.com`.
- Windows Defender detects it as `HackTool:Win32/Crack!MTB`.
- The bundled readme tells you to install StartAllBack and disable Defender.

### `IDM_6.4x_Crack_v20.6.exe`

SHA256: `BCB21F1B4B14892370D2E935BCDB20FEAE7FF36D8D7EAB8BF24A72EF43B01F89`

- Unsigned and packed (`.dosx` / `.fish` sections, 7.9 entropy).
- Drops a VBS file into `%TEMP%` (Defender previously logged `CRK_UPDT_*.vbs`).
- It is not needed.

## What the batch verifies

### Official installer

```
https://download.internetdownloadmanager.com/idman643build19.exe
SHA256 AB577063D4D157CACF126D38DB237886493E5888A3E1E259DFB72E95B297376B
Signer CN=Tonec Inc.
Installs IDM 6.43.19.2
```

The batch refuses to run the installer unless the Authenticode status is `Valid` and the signer matches Tonec Inc.

### Activation code

The activation routine is `freeze.ps1`, stored in this repository and embedded in the batch as base64. The batch decodes it at runtime into `%LOCALAPPDATA%\IDM_Clean\freeze.ps1` and executes it, so no external script is downloaded and the batch remains a single file.

## Freeze mode

Freeze mode does not write a serial and does not patch `IDMan.exe`. It:

- removes the trial timestamp values under `HKCU\Software\DownloadManager`
- sets `AdvIntDriverEnabled2=1` under `HKLM\SOFTWARE\Wow6432Node\Internet Download Manager`
- locks the IDM CLSID keys with a deny ACE so IDM cannot update its trial state

On the test machine, six CLSID keys were locked and a write attempt returned `Access is denied`.

## Logs

```
%LOCALAPPDATA%\IDM_Clean\idm_clean.log
%LOCALAPPDATA%\IDM_Clean\freeze.log
%LOCALAPPDATA%\IDM_Clean\backup\
```

## Status check

`IDM_Clean_Activate.cmd /status` runs the same PowerShell with `-Mode status`. It only reads state: it reports the IDM version, whether IDM is running, `AdvIntDriverEnabled2`, the HKCU trial values, and for each detected CLSID key whether it is `LOCKED` or `WRITABLE`. It prints `RESULT: FROZEN` when all detected keys are locked. A key is considered locked when `OpenSubKey` cannot open it — a write attempt is not needed.

Note that IDM recreates some `HKCU\Software\DownloadManager` trial values when it starts; that does not undo the freeze. The CLSID key locks are the mechanism that holds the trial state.

## Rollback

Run:

```bat
IDM_Clean_Activate.cmd /reset
```

The activator writes `.reg` backups to `%LOCALAPPDATA%\IDM_Clean\backup\` before changing CLSID keys. To remove IDM entirely, use Windows Settings > Apps.
