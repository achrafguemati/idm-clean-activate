# Security policy

## Supported versions

Security fixes are applied to the latest release on `main`. Older releases are
not maintained.

## Reporting a vulnerability

Do **not** open a public issue for a security problem.

Use GitHub's private vulnerability reporting:

<https://github.com/achrafguemati/idm-clean-activate/security/advisories/new>

Please include:

- the release or commit you tested,
- Windows and PowerShell versions,
- exact reproduction steps,
- the impact you believe it has,
- the log file if relevant (`%LOCALAPPDATA%\IDM_Clean\activate.log`).

`FName` is masked in logs. Remove any other personal data before sending.

You can expect an initial response within a few days. Please allow time for a
fix before public disclosure.

## Threat model

This tool intentionally modifies a signed third-party binary (`IDMan.exe`) and
registry values. It is a local, user-initiated tool that requires administrator
rights. It is **not** a service, does not listen on a network port, and does not
run in the background.

### Trust boundaries

| Input | Trust decision |
|---|---|
| `IDMan.exe` on disk | Never trusted blindly; every patch site must match a signature, and every byte must be original or patched |
| Official installer | Must have a valid Authenticode signature from `CN=Tonec Inc.` |
| Pinned fallback installers | Must match a hardcoded SHA-256 **and** carry the Tonec signature |
| GitHub raw files | Pinned to a resolved commit; SHA-256 printed for manual verification |
| Registry backup JSON | Local file; used only to restore values |

### What the tool does not do

- It does not download or execute any crack executable.
- It does not disable Defender, install drivers, create services, schedule tasks,
  or add startup entries.
- It does not patch Windows files or other applications.
- It does not send telemetry, analytics or account data anywhere.
- It does not print the real account name (`FName`); it is always masked.

### Known limitations

- The patch removes the Authenticode signature from `IDMan.exe`. Windows may
  report the file as unsigned, and antivirus may flag the modified binary.
- IDM can update itself and replace the patched binary. The activator detects
  this and can patch the new build if the code layout matches. It cannot prevent
  the update.
- The tool requires administrator rights because `IDMan.exe` lives in
  `Program Files` and `AdvIntDriverEnabled2` is under `HKLM`.
- `irm ... | iex` is inherently a remote-code-execution pattern. Use the released
  files and verify their SHA-256 if that model is not acceptable.

## Verifying a release

Every release ships `SHA256SUMS`. On Windows:

```powershell
Get-FileHash .\IDM_Clean_Activate.ps1 -Algorithm SHA256
Get-Content .\SHA256SUMS
```

The hash must match the corresponding line. The installer files referenced by the
script are verified again at run time.
