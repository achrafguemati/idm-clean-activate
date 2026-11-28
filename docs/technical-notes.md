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

### Activation script

```
https://github.com/qilaidev/IDM-Activation-Script-Chinese
commit 7918325a8875e4c5f7bdaae194d0a1acb8857e65
IAS.cmd SHA256 AC05E42A41D186930DD9676F1B3502C29D1C6EA8003E17229632ED3185DC85AB
```

The raw GitHub file is LF-terminated and GBK-encoded. The batch verifies the hash first, then converts LF to CRLF at the byte level (preserving GBK) and runs it under code page 936.

## Freeze mode

`/frz` does not write a serial and does not patch `IDMan.exe`. It:

- removes the trial timestamp values under `HKCU\Software\DownloadManager`
- sets `AdvIntDriverEnabled2=1` under `HKLM\SOFTWARE\Wow6432Node\Internet Download Manager`
- locks the IDM CLSID keys with a deny ACE so IDM cannot update its trial state

On the test machine, six CLSID keys were locked and a write attempt returned `Access is denied`.

## Logs

```
%LOCALAPPDATA%\IDM_Clean\idm_clean.log
%LOCALAPPDATA%\IDM_Clean\ias.log
```

`ias.log` is GBK-encoded because the activation script is Chinese.

## Rollback

Run:

```bat
IDM_Clean_Activate.cmd /reset
```

The activation script also writes `.reg` backups to `%SystemRoot%\Temp` before changing CLSID keys. To remove IDM entirely, use Windows Settings > Apps.
