# Changelog

All notable changes to this project are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/) and the
project uses semantic versioning.

## [Unreleased]

### Added

- Automatic discovery of future IDM versions. The download page parser now
  accepts any `idmanNNbuildNN.exe` name and splits the prefix into major/minor
  (`643` → 6.43, `74` → 7.4, `704` → 7.04), so activation is not hardcoded to
  6.43 and will try a future 7.4-style release.
- A local last-good cache under `%LOCALAPPDATA%\IDM_Clean\last-good\`. Every
  successful activation saves the final patched `IDMan.exe` plus version and
  SHA-256 metadata. If a newer official build cannot be patched or fails its
  live licence check, the activator restores this last working build before the
  pinned known-good installers.
- Status reports `Last good build : <version>  (saved for automatic fallback)`.

### Changed

- Activation now always tries the newest official build first, then the last
  build that actually worked on this PC, then the pinned verified fallback.
  The console and log name both the failed build and the restored working build.
- The installer-name and download-page tests cover current and hypothetical
  future versions; the offline suite is now 39 checks.

### Fixed

- IDM 6.43.21.9 showed **Internet Download Manager Registration** on every start
  even while IDM reported a full licence. Build 21.9 added a third registration
  gate in its startup status check; the 33-byte patch set missed it, so the
  branch fell through to the dialog when `Serial` was absent. Added the optional
  `registration check 21.9` signature (`JE` → `JMP` at RVA `0x9181E`, one byte)
  and the 6.43.21.9 known-good hashes. The required plan stays 33 bytes; builds
  carrying the new sequence get 34 bytes.
- The live check could report a false failure after activation rewrote the
  registry values. IDM's first launch then shows its informational "registry
  keys had been damaged" notice (titled `Intenet Download Manager`, IDM's own
  typo) before the main window. The live check now probes visible top-level
  windows for up to 30 seconds, dismisses that notice, fails if any Registration
  dialog appears, requires the normal main window, and keeps watching for 12
  seconds afterwards. It restores the last-good or pristine build when IDM does
  not start, shows the Registration dialog, or does not report a full licence.
- Last-good restore now accepts a cached build whose hash is already known-good
  even when it matches the failed live file, so a transient startup failure does
  not discard a working build.
- The offline tests cover the optional 21.9 signature, patched patterns and the
  four known-good builds without changing the 39-check total.

## [3.15.0] - 2026-12-21

### Added

- Optional `IDM_Clean_Update.cmd` desktop entry point. It checks the current
  state, installs or activates IDM when needed, and then opens About.
- Optional `IDM_Clean_About.ps1`. It opens IDM's real About window and swaps the
  native **Check for Update** button (control 1161) for one that runs the full
  status/update flow. `IDMan.exe` is never modified and no background process is
  left running.
- Tests for the update launcher, the About-window command/control IDs, and the
  rule that the helper never reads the account name.

- Disabled IDM's automatic update check with a 13th binary signature: the
  `LastCheckQU` helper that arms the automatic update timer now always returns
  0 (`33 C0 C3`). The automatic update dialog never appears; manual **Help →
  Check for updates** still works because it uses a separate path.

### Fixed

- A fresh install failed while verifying the downloaded installer: the message
  passed a bare `+` as the colour argument, so `Write-Host` rejected it. The
  concatenation is now parenthesised, and a test fails the suite if any `Say`
  call ever binds `+` as a colour again.
- If updating an existing install produced an unrecognised build, the update
  catch previously reported "continuing with the installed build" without
  restoring a working one. It now validates the result and automatically falls
  back to the verified known-good installer when the new build cannot be
  patched.

### Changed

- The firewall-style update block is gone: **Help → Check for updates** works
  again. The automatic check is now disabled by the binary patch above; no
  firewall rule or `hosts` entry is used.
- `LstCheck` now uses a four-digit year (`12/31/2099`) so IDM cannot read it as
  1999 and treat the hint as overdue.
- `status` reports `Auto update : blocked by patch (manual Help > Check for
  updates still works)` when the build is fully patched, otherwise says it is
  not blocked until activation patches that build.
- The trial-branch signature now wildcards its trailing `lea` displacement, so
  IDM 6.43 build 21 (6.43.21.8) is recognised and patched. The patch plan is now
  33 bytes (27 signature + 6 PE bytes) and all three builds remain verified.
  Updated the known-good hashes for builds 19.2, 20.2 and 21.8.

## [3.14.0] - 2026-12-06

### Added

- `preview` mode plus `-Preview` / `-WhatIf`: prints the exact patch and
  registry plan and writes nothing.
- `-NoUpdate` and `-NoNetwork` switches; `-NoNetwork` also refuses downloads.
- `restore` now puts back the registry values saved before the first
  activation, including deleting values that did not exist before. When the
  registry already holds the activator's own state, it does not invent a fake
  "original" snapshot.
- `status` reports the licence state, backup, registry backup and integration
  files in one place.
- Built-in known-good hashes for 20.2 as well as 19.2 in `selftest`.
- `tools/Test-Project.ps1` offline test harness.
- GitHub Actions CI (PowerShell 5.1 and 7) and a release workflow.
- `AGENTS.md` and project OpenCode commands, agent and skill.
- `SECURITY.md`, `CHANGELOG.md`, `docs/testing.md`, `docs/release.md`.
- Friendly top-level error handler: unexpected failures print one message and
  the log path instead of a raw stack trace.

### Changed

- The automatic fallback now prefers Tonec's current official **build 20**
  installer, then the archived, SHA-256-pinned **build 19.2** copy.
- `Install-IdmPackage` stops IDM first, checks the installer exit code, verifies
  the resulting build and requires the patch engine to recognise it.
- IDM discovery uses `HKCU\Software\DownloadManager\ExePath`, App Paths,
  uninstall entries and default folders, not only the default path.
- `IDMan.exe` is written through a temporary file with an atomic replace and
  hash verification at every stage.
- PE parsing validates headers, optional header and section bounds, and computes
  checksum/certificate offsets instead of hardcoding them.
- `Get-PatchPlan` caches plans by SHA-256 and derives the site count from the
  signature table.
- Date strings use the invariant culture (`MM/dd/yy`).
- Downloads send a project User-Agent and force TLS 1.2.
- The latest-build parser takes the highest `idman643buildNN.exe` on the page.
- `bootstrap.ps1`, `diag.ps1` and `watch.ps1` pin a commit SHA, force TLS 1.2,
  send a User-Agent, use Windows PowerShell reliably under PowerShell 7, and
  pause with a readable message on failure.
- The launcher initialises `RC`, never exits with an undefined code, drops
  duplicated version strings, and documents the new modes.
- README and `docs/technical-notes.md` rewritten to match the implementation.

### Fixed

- `Format Version` typo that could break the post-install message.
- Empty integration-file lists could crash `status` under strict mode.
- `-Mode preview` did not set preview mode, so the preflight could install IDM.
- `-WhatIf` with `restore` would have performed a real restore; it now previews.
- A live-check failure could leave the patched binary in place if the backup was
  locked; IDM is now stopped before restoring.
- Log rotation and per-run log headers.
- `Get-LatestIdmRelease` retries once and logs the failure reason.
- `restore -Preview` no longer asks for administrator rights.
- PowerShell and workflow files are stored and shipped with LF line endings,
  so the SHA-256 values `bootstrap.ps1` prints match the release `SHA256SUMS`.

## [3.13.0] - 2026-12-05

### Added

- Live check of Tonec's official download page.
- `[Y/n]` prompt before installing or updating IDM.
- No prompt when the installed build is already the latest.

### Changed

- Pinned 19.2 remains the fallback.
- `-Force` skips the fallback install but never bypasses signature checks.

## [3.12.0] - 2026-12-04

### Added

- Version-agnostic signature engine: 12 signatures / 30 bytes found by pattern,
  verified byte-identical against known-good 19.2 and 20.2 files.
- PE-derived checksum and certificate-table offsets.

## [3.10.0] - 2026-12-03

### Added

- Automatic installation of a verified 6.43 build when IDM is missing.
- SHA-256 + Authenticode verification of the pinned installer.

## [3.9.1] - 2026-12-02

### Added

- `watch` mode to catch `IDMan.exe` being reverted by an update.

## [3.9.0] - 2026-12-02

### Added

- Support for 6.43.19.3.
- Automatic restore of a signed pristine backup when another tool modified the
  live binary.

## [3.8.0] - 2026-12-01

### Added

- One-byte patch that skips the "main IDM executive file is damaged" download
  nag.

## [3.7.0] - 2026-11-30

### Added

- Detection and reporting of missing browser-integration files.

## [3.6.0] - 2026-11-29

### Added

- One-line `bootstrap.ps1` installer.
- Correct UTF-8 handling in the README.

## [3.5.0] - 2026-11-28

### Changed

- The Windows account name is never printed or logged; `FName` is masked.

## [3.4.0] - 2026-11-27

### Added

- Documentation for the manual "Check for Update" button.

## [3.3.0] - 2026-11-26

### Fixed

- Corrected the update claim and confirmed clean-install activation.

## [3.2.0] - 2026-11-25

### Added

- Step 7: restart IDM and leave it running.

## [3.1.0] - 2026-11-24

### Added

- Version guard and IDM update handling.

## [3.0.0] - 2026-11-23

### Added

- First self-contained activation with a real live licence check.
- Launcher that never closes before the result is visible.
