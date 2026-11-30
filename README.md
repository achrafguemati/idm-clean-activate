# IDM Clean Activate v2.0 - In-Memory Patching

A self-contained batch script that applies **lifetime activation** to Internet Download Manager (IDM) by patching IDMan.exe **in memory at runtime** — the same technique used by crack tools.

---

## How It Works

The crack EXE (`IDM_6.4x_Crack_v20.6.exe`) patches IDMan.exe **at runtime in memory**, so IDM never detects the modification. This script does the **exact same thing**:

1. Starts IDMan.exe in a **suspended state** (CREATE_SUSPENDED)
2. Patches **29 code bytes** in its memory at known offsets
3. Patches **5 occurrences** of "Trial" → "Full " in memory
4. **Resumes** the process
5. IDM runs with patched code — **never detects modification**

This is fundamentally different from patching the file on disk, which IDM detects and reverses.

---

## Files in This Repository

| File | Purpose |
|------|---------|
| `IDM_Clean_Activate.cmd` | Main batch script |
| `IDM_Clean_Activate.ps1` | PowerShell activation script (in-memory patching) |
| `README.md` | This documentation |
| `LICENSE` | MIT License |
| `.gitignore` | Git ignore rules |
| `.gitattributes` | Git line-ending rules |

---

## Usage

### Prerequisites

- Windows 10 or 11 (64-bit)
- IDM 6.43 Build 19 installed
- Administrator rights

### Run

```bat
IDM_Clean_Activate.cmd
```

Or with options:

```bat
IDM_Clean_Activate.cmd /register   # Lifetime registration (default)
IDM_Clean_Activate.cmd /freeze     # Trial freeze only
IDM_Clean_Activate.cmd /reset      # Unlock trial state, restart IDM
IDM_Clean_Activate.cmd /status     # Show current activation state
IDM_Clean_Activate.cmd /noupdate   # Skip IDM update check
IDM_Clean_Activate.cmd /help       # Show help
```

### After Running

1. Open IDM
2. Go to **Help → About**
3. Verify:
   - Version shows: `6.43 Build 19`
   - **No "Trial" text**
   - "Registered to:" shows your Windows username
4. Close and reopen IDM — registration should persist

---

## How It Works (In-Memory Patching)

The script patches IDMan.exe **while it's running**:

1. Starts IDMan.exe in a **suspended state** (`CREATE_SUSPENDED`)
2. Patches **29 code bytes** in its memory at known offsets
3. Patches **5 occurrences** of "Trial" → "Full " in memory
4. **Resumes** the process
5. IDM runs with patched code — never detects modification

### Binary Patches Applied

| Offset | Original | Patched | Effect |
|--------|----------|---------|--------|
| 0x00000158 | 5B FE | 87 E5 | Change conditional jump |
| 0x00000199-0x0000019D | 9A 66 70 29 00 | 00 00 00 00 00 | Zero out trial state |
| 0x0002D53D | 85 | 33 | XOR EAX,EAX |
| 0x0004C4F0-0x0004C4F8 | 83 E0 0F ... | B8 FF FF FF FF C0 7F 0F 90 | Force trial flag |
| 0x000545B8 | 74 | EB | JE → JMP (unconditional) |
| 0x00074C20 | 6A | C3 | PUSH → RET |
| 0x000756C0 | 6A | C3 | PUSH → RET |
| 0x0007B9D0 | 6A | C3 | PUSH → RET |
| 0x0007C820 | 6A | C3 | PUSH → RET |
| 0x00083440 | 6A | C3 | PUSH → RET |
| 0x00084240 | 55 | C3 | PUSH EBP → RET |
| 0x0009184C-0x0009184D | 0F 85 | 90 E9 | JNZ → NOP + JMP |
| 0x000F813E | 74 | EB | JE → JMP |
| 0x00132AD0 | 6A | C3 | PUSH → RET |
| 0x003F6724-0x003F672B | 01 1E 00 00 00 | 00 FF FF FF FF 7F | Override trial counter |

**String patching:** "Trial" → "Full " (5 occurrences)

### Registry Values Set

| Key | Value | Purpose |
|-----|-------|---------|
| `HKCU\Software\DownloadManager\FName` | Windows username | Registered user name |
| `HKCU\Software\DownloadManager\LName` | "" | Empty last name |
| `HKCU\Software\DownloadManager\Registered` | 1 | Registration flag |
| `HKLM\...\Internet Download Manager\AdvIntDriverEnabled2` | 1 | Activation flag |

### Trial Values Cleared

`tvfrdt`, `radxcnt`, `LstCheck`, `LastCheckQU`, `Serial`, `idmvers`

---

## Installation

1. Download `IDM_Clean_Activate.cmd` and `IDM_Clean_Activate.ps1`
2. Place both files in the same folder
3. Right-click `IDM_Clean_Activate.cmd` → **"Run as administrator"**
4. Click **Yes** on the UAC prompt
5. Open IDM → **Help → About** — should show **"Registered"**

---

## Why This Works

| Method | How It Works | IDM Detection |
|--------|--------------|---------------|
| Crack EXE | Patches IDMan.exe **in memory** at runtime | Not detected |
| This script | Patches IDMan.exe **in memory** at runtime | Not detected |
| Other scripts | Patch IDMan.exe **on disk** | Detected & reversed |

**Key difference:** Patching the file on disk triggers IDM's self-integrity check. Patching in memory does not.

---

## Disclaimer

This project is for **educational and personal use only**. It modifies copyrighted software (Internet Download Manager by Tonec Inc.). Use at your own risk. The author is not responsible for any damage, legal issues, or software malfunction resulting from use of this tool.

---

## License

[MIT License](LICENSE)