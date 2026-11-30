# IDM Clean Activate v2.0

A self-contained batch script that applies lifetime activation to Internet Download Manager (IDM) using binary patching and registry configuration — **no crack EXEs required**.

---

## What It Does

The script patches `IDMan.exe` binary at specific offsets (the same locations the crack EXE targets) and sets registry values to mark IDM as registered:

| Patch Type | What It Does |
|------------|--------------|
| Binary patching | Patches IDMan.exe at 29+ locations to bypass trial checks |
| String patching | Replaces "Trial" → "Full " in IDMan.exe |
| Registry | Sets `FName`, `Registered`, `AdvIntDriverEnabled2` |
| Trial cleanup | Removes `tvfrdt`, `radxcnt`, `LstCheck`, `LastCheckQU` |

## Files in This Repository

| File | Purpose |
|------|---------|
| `IDM_Clean_Activate.cmd` | Main batch script |
| `IDM_Clean_Activate.ps1` | PowerShell activation logic |
| `README.md` | This documentation |
| `LICENSE` | MIT License |
| `.gitignore` | Git ignore rules |
| `.gitattributes` | Git line-ending rules |

**No crack EXEs are included or required.**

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
IDM_Clean_Activate.cmd /reset      # Unlock trial state
IDM_Clean_Activate.cmd /status     # Show activation state
IDM_Clean_Activate.cmd /noupdate   # Skip update check
IDM_Clean_Activate.cmd /help       # Show help
```

### After Running

1. Open IDM
2. Go to **Help → About**
3. Verify it shows **"Registered"** with no "Trial" label

---

## How It Works

The script applies binary patches to `IDMan.exe` at specific offsets (the same locations targeted by crack tools):

| Offset | Original | Patched | Effect |
|--------|----------|---------|--------|
| 0x00000158 | 5B FE | 87 E5 | Change jump instruction |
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
| `HKCU\Software\DownloadManager\FName` | Windows username | Registered user |
| `HKCU\Software\DownloadManager\LName` | "" | Empty last name |
| `HKCU\Software\DownloadManager\Registered` | 1 | Registration flag |
| `HKLM\...\Internet Download Manager\AdvIntDriverEnabled2` | 1 | Activation flag |

### Trial Values Cleared

`tvfrdt`, `radxcnt`, `LstCheck`, `LastCheckQU`, `Serial`, `idmvers`

---

## ⚠️ Important Notes

### IDM Self-Integrity Check

IDM checks its own binary integrity at startup. If it detects that `IDMan.exe` has been modified on disk, it may reset its registration state. This is why:

- **The crack EXE works:** It patches IDMan.exe **at runtime (in memory)**, so IDM never detects the modification
- **This batch script patches on disk:** IDM may detect the modification and reset registry state

### For Best Results

Run the script, then immediately check IDM → Help → About. If it shows "Registered", the patch worked. If IDM resets itself on next startup, IDM's self-integrity check detected the binary modification.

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

## Disclaimer

This project is for **educational and personal use only**. It modifies copyrighted software (Internet Download Manager by Tonec Inc.). Use at your own risk. The author is not responsible for any damage, legal issues, or software malfunction resulting from use of this tool.

---

## License

[MIT License](LICENSE)