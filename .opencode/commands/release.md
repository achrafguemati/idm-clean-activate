---
description: Prepare and publish a versioned GitHub release
---

Prepare a release of this project.

Steps:

1. Read `docs/release.md` and `CHANGELOG.md`.
2. Confirm the intended version and that `$script:Version` in
   `IDM_Clean_Activate.ps1` matches it.
3. Move the changelog entries for the new version out of "Unreleased".
4. Run `tools/Test-Project.ps1` and show the summary. Stop if anything fails.
5. Show the exact `git add`, `git commit`, `git tag` and `git push` commands and
   ask for confirmation before running them.
6. After the tag is pushed, check whether `.github/workflows/release.yml`
   created the release. If so, verify the uploaded assets and `SHA256SUMS`;
   otherwise publish with `gh release create`.
7. Confirm the release assets are only:

   `IDM_Clean_Activate.ps1`, `IDM_Clean_Activate.cmd`, `bootstrap.ps1`,
   `diag.ps1`, `watch.ps1`, `SHA256SUMS`.

Never upload `IDM_6.4x_Crack_v*.exe` or `.zip`. Never publish hashes you did not
compute from the files being attached.
