# Release

## Checklist

1. Finish the change and update `README.md`, `CHANGELOG.md` and the version in
   `$script:Version` (`IDM_Clean_Activate.ps1`). There is no other version string
   to update — the launcher deliberately has none.
2. Run the offline suite:

   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File tools\Test-Project.ps1
   ```

3. Run the live modes on a machine with IDM:

   ```bat
   IDM_Clean_Activate.cmd status
   IDM_Clean_Activate.cmd selftest
   IDM_Clean_Activate.cmd preview -NoNetwork
   IDM_Clean_Activate.cmd
   ```

4. Commit, tag and push. The tag is what publishes the release:

   ```powershell
   git add -A
   git commit -m "v3.14.0: <summary>"
   git push origin main
   git tag v3.14.0
   git push origin v3.14.0
   ```

   `.github/workflows/release.yml` runs the offline suite, refuses a tag that
   does not match `$script:Version`, builds `SHA256SUMS` and creates the GitHub
   release with this version's `CHANGELOG.md` section as the notes.

   Manual fallback if the workflow cannot run:

   ```powershell
   $tag = 'v3.14.0'
   $assets = @(
       'IDM_Clean_Activate.ps1',
       'IDM_Clean_Activate.cmd',
       'bootstrap.ps1',
       'diag.ps1',
       'watch.ps1'
   )
   $lines = foreach ($f in $assets) {
       $h = (Get-FileHash $f -Algorithm SHA256).Hash.ToLowerInvariant()
       "$h  $f"
   }
   $lines | Set-Content SHA256SUMS -Encoding ascii
   gh release create $tag --title $tag --notes-file CHANGELOG.md ($assets + 'SHA256SUMS')
   ```

5. Verify the published hashes:

   ```powershell
   gh release view $tag --json assets --jq '.assets[].name'
   gh release download $tag --pattern SHA256SUMS --dir $env:TEMP
   Get-Content (Join-Path $env:TEMP 'SHA256SUMS')
   ```

## Asset rules

- Never attach `IDM_6.4x_Crack_v*.exe` or `.zip`. They are gitignored and must
  stay out of releases.
- `IDM_Clean_Activate.cmd` must keep CRLF line endings (`.gitattributes` enforces
  this on checkout).
- All PowerShell files are ASCII with no BOM.
- `*.ps1` and `*.yml` are pinned to LF in `.gitattributes`, and the release
  workflow refuses CRLF. This keeps the uploaded assets byte-identical to the
  files `bootstrap.ps1` downloads from `raw.githubusercontent.com`, so the
  hashes it prints match `SHA256SUMS`.
- `SHA256SUMS` lists lowercase hashes in `sha256sum` format.

## Version bumps

| Change | Bump |
|---|---|
| Documentation or comments only | patch |
| Bug fix, no behaviour change for working setups | patch |
| New mode, new flag, changed default flow | minor |
| Breaking change to command line or restore semantics | major |

## Post-release

- Confirm the README badge/link and the "latest release" URL still resolve.
- Run `bootstrap.ps1` once from a clean `%TEMP%` folder.
- Update the OpenCode skill if the patch table or invariants changed.
