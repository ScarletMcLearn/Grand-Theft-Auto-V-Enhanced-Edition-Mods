# Grand-Theft-Auto-V-Enhanced-Edition-Mods

**Isolated development only — not a production mod manager.** Actual game deployment remains blocked because of unresolved security findings. Do not use this code to install mods into a game directory. Runtime compatibility with GTA V Enhanced 1.0.1013.20 has not been tested.

The owner accepts the existing installation and does not require reinstalling it as a condition of software development. This decision does not independently establish the safety of `RUNE64.dll`, `version.dll`, or `socialclub.dll`; deployment remains blocked pending a separate controlled evaluation.

Source checkout: `G:\Games\Grand-Theft-Auto-V-Enhanced-Edition-Mods`. Operational files: `G:\Games\GTA V Enhanced Mods`. Actual game: `G:\Games\Grand Theft Auto V Enhanced`. The ten user-facing launchers are directly under `G:\Games` with the `GTA V - ` prefix; source launchers remain in this repository.

The repository contains PowerShell scripts, local component inventory and intended profiles. It does not contain the game, mod archives, trainer binaries, user backups or saved games. Component hashes describe a local baseline and do not prove authenticity. Rampage compatibility with game version 1.0.1013.20 is unverified.

`Scripts/Manage-Mods.ps1` uses the shared engine for isolated fixture operations. It supports `Status`, `Verify`, `Install`, `Enable`, `Disable`, `Backup`, `Restore`, `BackupGameSaves`, `Recover`, `Uninstall`, `Test`, and `Help`. Without a fixture path, `Status` and `Verify` report the security block and inspect staged component hashes; game mutations are refused. The original local component manifests contain machine-specific paths.

```powershell
pwsh -NoProfile -File 'G:\Games\GTA V Enhanced Mods\Scripts\Manage-Mods.ps1' -Action Status
pwsh -NoProfile -File 'G:\Games\GTA V Enhanced Mods\Scripts\Manage-Mods.ps1' -Action Verify
pwsh -NoProfile -File 'G:\Games\GTA V Enhanced Mods\Scripts\Manage-Mods.ps1' -Action Test
pwsh -NoProfile -File 'G:\Games\Grand-Theft-Auto-V-Enhanced-Edition-Mods\Scripts\Sync-Operational.ps1' -WhatIf
```

Remove `-WhatIf` from the final command to synchronize explicitly approved files and launchers. The script backs up replaced files, verifies hashes, preserves mod data, and refuses unrecognized launcher changes. Review its output before applying changes.

The test runner creates harmless fixtures under `Engine Tests`; it does not execute mod binaries or the game. Fixture-only operations accept `-FixtureRoot` within that directory. `Enable -Profile Vanilla` uses the installed Rampage manifest to remove managed fixture files and preserve recognized settings. `-WhatIf` previews supported mutations. `Backup` creates a verified snapshot while fixtures are enabled; `Restore -BackupPath <directory>` refuses collisions, and `-Replace` explicitly permits replacement after saving the current fixture state. Snapshot hashes establish consistency, not authenticity. Actual GTA V Enhanced save location has not been verified on this machine; only fixture save backups are supported.

The `.cmd` launchers invoke the manager using PowerShell 7 (`pwsh.exe`) and show the result. Real-game enable, disable, restore, backup and uninstall remain blocked; launchers do not silently operate on fixtures. `GTA V - Run Tests.cmd` runs all checks. Launcher names map directly to Status, Enable, Disable, Verify, Backup, Restore, Backup Game Saves, Recover, Uninstall and Run Tests. In explicitly specified fixtures, Restore lists verified backups for selection; changed settings require the explicit `-Replace` argument and are backed up first. Actual-game restore remains blocked.

Legacy simulation data and schema-1 ledgers are not migrated or removed. For a recovery conflict, stop and preserve the reported journal, temporary files, target and backups; copy them separately and compare hashes before any manual action. Interrupted restores and ambiguous artifacts require manual inspection. Verified temporary copies cover isolated install, restore and recovery; abnormal termination can leave evidence requiring review. Test backups are stored under each fixture's `State/Backups`. Disabling managed mods does not establish that a game installation is clean or safe for Online.

Fixture tests cover real worker termination during installation copying, before its ledger commit, removal, restoration, recovery copying and backup creation. These tests do not establish actual GTA V runtime compatibility.

Latest fixture verification: two repository runs and one synchronized operational run each passed 48 shared-engine, 31 CLI, 15 launcher, six interruption and six synchronization checks (106 total). The 26 staged component files matched local integrity manifests.

Inspection found `Documents\Rockstar Games\GTAV Enhanced` and `AppData\Local\Rockstar Games\GTAV Enhanced`, but no `Profiles` directory or verified Story Mode save files in those locations. Steam was not registered in the inspected current-user registry and no Rockstar directory was found under Saved Games. The game-save launcher therefore reports that real saves are unavailable; it does not modify saves.

## Phase 6B candidate — not validated or authorized

This branch adds exact-path actual-game routing through the existing engine. `Manifests/DeploymentApproval.json` remains pending: independent review must establish security, component origin and exact-build compatibility, and pin the reviewed executable, signer, inventory and profile. Explicit `-AuthorizeDeployment` is additional, not an override. Unresolved executable candidates block operations. The management lock rechecks live conditions but cannot stop an external launcher. The current installation remains blocked.

Actual ledgers are intended for `State`, managed snapshots for `Backups/Managed`. Ten empty leaf directories were identified in the uploaded Rampage 1.4E archive; the manager creates them and retains directories on removal. Text resources are classified conservatively as editable. Recognized text data is backed up; logs and sounds remain in place. Actual save backup needs a separately verified Enhanced profile recorded locally in `State/verified-save-profile.json` (schema 1, edition Enhanced, absolute path and evidence); no path is assumed. Enable requires a backup matching current saves. No automatic game-save restoration exists.

Candidate commands after independent review: `Manage-Mods.ps1 -Action Enable -AuthorizeDeployment -WhatIf`, `-Action Disable -AuthorizeDeployment`, `-Action Backup -AuthorizeDeployment`, `-Action Restore -AuthorizeDeployment`, `-Action Recover -AuthorizeDeployment`, and `-Action BackupGameSaves`. Existing launchers do not silently authorize real mutations. This candidate was not run on Windows. The earlier 112 reported checks are historical, not a passing result for this branch. Do not merge or synchronize until Windows regression and boundary tests are complete.

The fixture CLI and actual wrapper use the same command router for management mutations. Executable destinations are restricted to the reviewed mod scope. Additional route tests cover fixture lifecycle and pure approval/process guards; they do not prove actual deployment works.
