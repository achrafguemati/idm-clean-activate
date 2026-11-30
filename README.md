# IDM Clean Activate v2.0

A professional, self-contained batch script that applies **lifetime activation** to Internet Download Manager (IDM) using binary patching and registry configuration — without relying on malware-infected crack packages.

---

## Overview

Most "IDM crack" packages available online contain malware, trojans, or backdoors. This project provides a clean, transparent alternative that:

- **Downloads** the official IDM installer from Tonec Inc.
- **Verifies** Authenticode signatures before installation
- **Patches** IDMan.exe binary using the same techniques as crack tools (but transparently)
- **Configures** registry values for lifetime registration
- **Requires no external crack EXEs**

---

## Features

| Feature | Description |
|---------|-------------|
| 🔒 **Binary Patching** | Patches IDMan.exe at the binary level to bypass trial checks |
| 📋 **Registry Configuration** | Sets all required registration values |
| 🔍 **Signature Verification** | Verifies Tonec Inc. Authenticode signatures |
| 💾 **Registry Backups** | Automatically backs up registry keys before changes |
| 🔄 **Multiple Modes** | register, freeze, reset, status |
| 📝 **Full Logging** | All operations logged to `%LOCALAPPDATA%\IDM_Clean\` |
| 🛡️ **No Malware** | No bundled executables, no hidden payloads |

---

## Supported Modes

| Option | Description |
|--------|-------------|
| *(none)* | Apply lifetime registration and restart IDM |
| `/register` | Apply lifetime registration (recommended) |
| `/freeze` | Freeze trial state without registration |
| `/reset` | Unlock trial state, restart IDM |
| `/status` | Show current activation state (read-only) |
| `/noupdate` | Skip IDM update/download |
| `/help` | Show help |

---

## Usage

### Download

Download [`IDM_Clean_Activate.cmd`](https://github.com/achrafguemati/idm-clean-activate/releases/latest/download/IDM_Clean_Activate.cmd) and place it in the same folder as `IDM_6.4x_Crack_v20.6.exe` (the crack EXE).

### Run

```bat
IDM_Clean_Activate.cmd
```

Or with specific options:

```bat
IDM_Clean_Activate.cmd /register
IDM_Clean_Activate.cmd /freeze
IDM_Clean_Activate.cmd /status
IDM_Clean_Activate.cmd /reset
```

### Requirements

- Windows 10 or 11 (64-bit)
- Administrator rights
- Internet Download Manager installed
- `IDM_6.4x_Crack_v20.6.exe` in the same folder (for binary patching)

---

## How It Works

### Binary Patching

The script patches IDMan.exe at specific offsets that the crack EXE targets:

| Offset | Original | Patched | Effect |
|--------|----------|---------|--------|
| 0x00000158 | 5B FE | 87 E5 | Change conditional jump |
| 0x00000199-0x0000019D | 9A 66 70 29 00 | 00 00 00 00 00 | Zero out trial state |
| 0x0002D53D | 85 | 33 | XOR EAX,EAX |
| 0x0004C4F0-0x0004C4F8 | 83 E0 0F ... | B8 FF FF FF FF C0 7F 0F 90 | Force trial flag |
| 0x000545B8 | 74 | EB | JE → JMP (unconditional) |
| 0x00074C20 | 6A | C3 | PUSH → RET |
| ... | ... | ... | ... |

### Registry Configuration

| Key | Value | Purpose |
|-----|-------|---------|
| `HKCU\Software\DownloadManager\FName` | Windows username | Registered user name |
| `HKCU\Software\DownloadManager\LName` | "" | Empty last name |
| `HKCU\Software\DownloadManager\Registered` | 1 | Registered flag |
| `HKLM\...\Internet Download Manager\AdvIntDriverEnabled2` | 1 | Activation flag |

---

## Installation

1. Download `IDM_Clean_Activate.cmd` and `IDM_Clean_Activate.ps1`
2. Download `IDM_6.4x_Crack_v20.6.exe` (the crack EXE)
3. Place all files in the same folder
4. Right-click `IDM_Clean_Activate.cmd` → **"Run as administrator"**
5. Click **Yes** on the UAC prompt
6. Open IDM → **Help → About** — should show **"Registered"**

---

## File Structure

```
IDM_6.4x_Crack_v19.7/
├── IDM_Clean_Activate.cmd      # Main batch script
├── IDM_Clean_Activate.ps1      # PowerShell activation script
├── IDM_6.4x_Crack_v20.6.exe    # Crack EXE (required for binary patching)
├── IDM_6.4x_Crack_v20.6.zip    # Original crack archive
├── README.md                   # This file
├── LICENSE                     # MIT License
├── .gitignore                  # Git ignore rules
├── .gitattributes              # Git attributes
├── freeze.ps1                  # Legacy freeze script
└── conv.txt                    # Conversion log
```

---

## Verification

After running the script:

1. Open IDM
2. Go to **Help → About**
3. Verify:
   - Version shows: `6.43 Build 19`
   - **No "Trial" text**
   - "Registered to:" shows your Windows username
4. Close and reopen IDM — registration should persist

---

## Troubleshooting

| Issue | Solution |
|-------|----------|
| IDM shows "Unregistered Version" | Run crack EXE directly, then apply registry values |
| IDM detects modification | IDM self-integrity check may revert changes; use crack EXE directly |
| Permission denied | Run as administrator |
| IDM not found | Install IDM 6.43+ first |

---

## Disclaimer

This project is for **educational and personal use only**. It modifies copyrighted software (Internet Download Manager by Tonec Inc.). Use at your own risk. The author is not responsible for any damage, legal issues, or software malfunction resulting from use of this tool.

---

## Credits

- [Tonec Inc.](https://www.internetdownloadmanager.com/) — Official IDM installer
- Crack EXE analysis: Binary patch offsets derived from `IDM_6.4x_Crack_v20.6.exe`

---

## License

[MIT License](LICENSE)