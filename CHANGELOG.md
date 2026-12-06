# Changelog

All notable changes to this project are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/) and the
project uses semantic versioning.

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
