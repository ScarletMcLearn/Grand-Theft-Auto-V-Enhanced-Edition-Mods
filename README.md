# GTA V Enhanced Story Mode mods

**Actual deployment is blocked.** GTA V Enhanced 1.0.1013.20 has a valid Rockstar executable signature. Existing game-directory DLLs, historical mod provenance, exact-build Rampage compatibility and Story Mode save protection remain unresolved. See [release readiness](Documentation/RELEASE_READINESS.md) and [Rampage controls](Documentation/RAMPAGE_CONTROLS.md).

## Daily launchers

All ten launchers live directly in `G:\Games` with the `GTA V - ` prefix. They use the existing operational manager in `G:\Games\GTA V Enhanced Mods` and pause after printing the exit code.

| Launcher | Action |
| --- | --- |
| Mod Status | Show game, staging and deployment status |
| Verify Mods | Check staged hashes and actual-game preflight |
| Enable Mods | After approval and save backup, review the deployment preview and type ENABLE |
| Disable Mods | Close the game and launcher, then type DISABLE to snapshot and remove manager-owned files |
| Backup Mods | With mods enabled and the game closed, type BACKUP to make a verified snapshot |
| Restore Mods | Type RESTORE and select a verified snapshot. Type REPLACE only to authorize overwriting the listed settings |
| Backup Game Saves | Back up recognized saves from the verified Enhanced profile with the game closed |
| Recover Mods | Type RECOVER to run supported transaction recovery. Preserve files and follow the printed error if recovery blocks |
| Uninstall Mods | Type UNINSTALL to remove manager-owned components |
| Run Tests | Run the unified suite against isolated fixture data |

Once all gates pass, enable the profile, start from the supported game platform, load Story Mode and press F5. Rockstar documents its Story Mode BattlEye setting in the [BattlEye FAQ](https://support.rockstargames.com/articles/1nenwhZlVrJY6CTFeSS2Fx/grand-theft-auto-online-battleye-faq). Use the trainer in Story Mode only. To play without managed mods, close the game and launchers, run Disable Mods and confirm removal succeeded before restarting.

## Storage and safety gates

- Source lives in `G:\Games\Grand-Theft-Auto-V-Enhanced-Edition-Mods`. The actual game lives in `G:\Games\Grand Theft Auto V Enhanced`. Executables, archives, saves and personal settings stay outside Git.
- Actual ledgers and the verified save profile record live in operational `State`. Trainer snapshots go to `Backups\Managed`. Save backups go to `Backups\Game Saves`. The manager never restores Story Mode saves automatically.
- Approval pins the reviewed version, executable hash and signer, inventory and profile. Before enable, the manager also checks the live installation, staged files, game processes, existing files, free space and a backup matching the current saves. Authorization prompts require the reviewed policy to pass.
- Legacy simulation data and schema-1 ledgers are kept. If recovery reports ambiguous artifacts or an interrupted restore, preserve the journal, backups and reported files for inspection.
- Removal verifies ownership and preserves supported settings and generated data. GTA Online requires its own supported game configuration and security checks.

## Maintenance

Run `pwsh -NoProfile -File .\Scripts\Manage-Mods.ps1 -Action Test` from source to test harmless fixtures. Fixture operations require an explicit `-FixtureRoot` under `Engine Tests`. Recorded compatibility evidence and test evidence are in [release readiness](Documentation/RELEASE_READINESS.md).

Preview source sync with `pwsh -NoProfile -File .\Scripts\Sync-Operational.ps1 -WhatIf`. Review the list, then omit `-WhatIf` to sync. The script hashes and backs up replaced files and refuses unrecognized launcher changes.
