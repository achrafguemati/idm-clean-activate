# IDM Clean Activate

A single Windows batch file that updates **Internet Download Manager** to the latest official version and keeps it usable — without the malware commonly bundled with IDM cracks.

## Why

Most "IDM crack" packages are malware. This project never runs them. It uses only:

- the official installer from Tonec Inc.
- its own small, self-contained PowerShell routine that freezes IDM's trial state

No bundled executables, no binary patching, no Defender exclusions, no third-party activation script.

## Features

- Downloads the official installer from `internetdownloadmanager.com`
- Verifies the **Tonec Inc.** Authenticode signature before running it
- Installs or updates IDM silently
- Applies **freeze-trial** using code embedded in the batch — nothing is downloaded
- Backs up the affected registry values before changing them
- Restarts IDM

## Requirements

- Windows 10 or 11 (64-bit)
- Administrator rights
- Internet connection

## Usage

Download [`IDM_Clean_Activate.cmd`](https://github.com/achrafguemati/idm-clean-activate/releases/latest/download/IDM_Clean_Activate.cmd) and double-click it, or run it from a terminal:

```bat
IDM_Clean_Activate.cmd
```

| Option | Description |
| --- | --- |
| *(none)* | Update IDM, freeze the 30-day trial, restart IDM |
| `/reset` | Unlock the trial state, restart IDM |
| `/noupdate` | Skip the IDM update |
| `/yes` | Auto-confirm quarantine of known-malware files |
| `/help` | Show help |

## How it works

1. Finds the latest official installer on the IDM download page.
2. Downloads it and checks the signature is valid and signed by Tonec Inc.
3. Installs it with the official `/skipdlgs` switch.
4. Writes an embedded PowerShell script and runs it to back up registry keys, remove IDM's trial timestamp values, find and lock the IDM CLSID keys, and set `AdvIntDriverEnabled2=1`.
5. Restarts IDM.

The activation code lives inside the `.cmd` file as base64, so the batch is genuinely one file and needs no external script. The readable source is also provided as `freeze.ps1` in this repository.

## Notes

- In freeze mode IDM still identifies itself as a trial copy. That is expected.
- The script edits registry ACLs, so antivirus may flag it. This project does **not** disable Defender or add exclusions.
- Logs and registry backups are written to `%LOCALAPPDATA%\IDM_Clean\`.
- Tested with IDM **6.43.19.2** on Windows 10/11.

## Credits

- [Tonec Inc.](https://www.internetdownloadmanager.com/) — official IDM installer.

## Disclaimer

This project is for personal and educational use. It downloads third-party software; review the script and comply with your local laws and the IDM license terms.
