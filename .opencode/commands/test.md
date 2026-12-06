---
description: Run the offline test suite and summarise failures
---

Run the repository test harness:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\Test-Project.ps1
```

If a pristine `IDMan.exe.BAK` exists, also run:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File IDM_Clean_Activate.ps1 -Mode status
powershell -NoProfile -ExecutionPolicy Bypass -File IDM_Clean_Activate.ps1 -Mode selftest
```

Report:

- the exact command(s) and exit codes,
- every failing check with its message,
- the smallest likely cause,
- whether anything under `C:\Program Files (x86)\Internet Download Manager` was
  read only or modified.

Do not claim success without the real output.
