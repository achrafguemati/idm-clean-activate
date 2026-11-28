# IDM Clean Activate

A single Windows batch file that updates **Internet Download Manager** to the latest official version and keeps it usable — without the malware commonly bundled with IDM cracks.

## Why

Most "IDM crack" packages are malware. This project never runs them. It uses only:

- the official installer from Tonec Inc.
- the open-source [IDM Activation Script](https://github.com/qilaidev/IDM-Activation-Script-Chinese)

No bundled executables, no binary patching, no Defender exclusions.

## Features

- Downloads the official installer from `internetdownloadmanager.com`
- Verifies the **Tonec Inc.** Authenticode signature before running it
- Installs or updates IDM silently
- Downloads the activation script from a pinned commit and verifies its SHA256
- Applies **freeze-trial** mode, which keeps IDM usable without a fake serial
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
| `/act` | Update IDM, apply a generated serial, restart IDM |
| `/reset` | Reset activation/trial, restart IDM |
| `/noupdate` | Skip the IDM update |
| `/yes` | Auto-confirm quarantine of known-malware files |
| `/help` | Show help |

## How it works

1. Finds the latest official installer on the IDM download page.
2. Downloads it and checks the signature is valid and signed by Tonec Inc.
3. Installs it with the official `/skipdlgs` switch.
4. Downloads the activation script, verifies its SHA256, converts LF to CRLF, and runs it with `/frz /silent`.
5. Restarts IDM.

Freeze-trial is the recommended mode. `/act` writes a generated registration, but IDM's online check may flag that serial as fake on some versions.

## Notes

- In freeze mode IDM still identifies itself as a trial copy. That is expected.
- Antivirus may flag the open-source activation script because it edits registry ACLs. This project does **not** disable Defender or add exclusions.
- Logs are written to `%LOCALAPPDATA%\IDM_Clean\`.
- Tested with IDM **6.43.19.2** on Windows 10/11.

## Credits

- [qilaidev/IDM-Activation-Script-Chinese](https://github.com/qilaidev/IDM-Activation-Script-Chinese) — open-source activation script (GPL-3.0).
- [Tonec Inc.](https://www.internetdownloadmanager.com/) — official IDM installer.

## Disclaimer

This project is for personal and educational use. It downloads third-party software; review the script and comply with your local laws and the IDM license terms.
