# Release and deployment readiness

## GitHub release

- PR #1 merged normally on 2026-11-29. Merge commit: `7bae671b877c79567195e3847e362a0fcf4c7768`.
- Tested implementation commit: `84a04f883395e87732a8904c1f72aaba7659cce3`.
- Merge contains command routing for actual-game operations, but does not authorize deployment.

## Recorded verification evidence

- Complete unified suite: 127 checks per run: 48 shared engine, 31 CLI, 15 launchers, six genuine process interruptions, six synchronization, six preflight, and 15 management-routing checks.
- Evidence supplied for two successful repository runs and one successful synchronized operational run: 381 passing checks total.
- 26 staged component files matched local integrity manifests. Local integrity hashes prove consistency, not publisher authenticity.
- No test was run for this documentation record.

## Compatibility and inventory

- Game executable observed: `GTA5_Enhanced.exe` version `1.0.1013.20`; valid Rockstar Games, Inc. Authenticode signature.
- Script Hook V `3725.0 / 1013.20` is inventory-matched. Its official instructions require `ScriptHookV.dll` and an ASI loader; this inventory supplies `dinput8.dll` and `xinput1_4.dll`. Runtime remains untested.
- Rampage `1.4E` declares target `1.0.1013.17`. No authoritative evidence found that establishes compatibility with `1.0.1013.20`; it remains unverified.
- DirectStorageFix `1.2` states it is needed from `1.0.1013.17` onward when DirectStorage prevents scripts from writing game-directory data, and requires `xinput1_4.dll`. It is not an independent authenticity or runtime-compatibility proof.
- Current reviewed inventory is 21 deployable files plus ten retained Rampage data directories. No extra component is approved for installation.

## Security and deployment status

- `DeploymentApproval.json` remains `approved: false`.
- Observed unresolved candidates: `RUNE64.dll` is unsigned; `socialclub.dll` and `version.dll` have Authenticode status `HashMismatch`. Their origin is not independently established.
- Existing `version.dll` is a material security finding and an unresolved load-path conflict.
- Existing Script Hook archive provenance and staged third-party binary provenance remain insufficiently established. No game or trainer binary was executed by this review.
- No verified Enhanced Story Mode save profile or `SGTA5####` save was found. `BackupGameSaves -WhatIf` correctly blocks; no backup was made and no save record was created.

**Actual Story Mode deployment: NO-GO.** Required independent binary provenance/security resolution, Rampage exact-build compatibility evidence, verified save path and backup, and explicit deployment authorization are absent.

## Supported commands after prerequisites are satisfied

All commands use the operational manager; mutation actions also require valid reviewed approval and explicit authorization.

```powershell
$m = 'G:\Games\GTA V Enhanced Mods\Scripts\Manage-Mods.ps1'
pwsh -NoProfile -File $m -Action Status
pwsh -NoProfile -File $m -Action Verify
pwsh -NoProfile -File $m -Action Enable -AuthorizeDeployment -WhatIf
pwsh -NoProfile -File $m -Action Disable -AuthorizeDeployment -WhatIf
pwsh -NoProfile -File $m -Action Backup -AuthorizeDeployment -WhatIf
pwsh -NoProfile -File $m -Action Restore -AuthorizeDeployment -BackupPath '<verified backup>' -Replace -WhatIf
pwsh -NoProfile -File $m -Action BackupGameSaves -WhatIf
pwsh -NoProfile -File $m -Action Recover -AuthorizeDeployment -WhatIf
pwsh -NoProfile -File $m -Action Uninstall -AuthorizeDeployment -WhatIf
```

Actual state belongs under operational `State`; managed snapshots belong under `Backups/Managed`; save backups belong under `Backups/Game Saves`. Removal is restricted to reviewed manager-owned inventory. Rollback preserves recognized Rampage settings/data and never restores game saves automatically. Actual rollback has not been demonstrated.

## Future authorized Story Mode validation

1. Verify unmodified game startup, then load Story Mode; identify real Enhanced save path and make/hash-check a backup.
2. Recheck approval, signatures/provenance, build compatibility, processes, collisions, transaction artifacts, hashes, and disk space.
3. Authorize controlled deployment; test startup, menu, keyboard/hotkeys, vehicle spawn, player settings, teleport, weapons, missions, save/load, configuration persistence, and stability.
4. Disable/remove trainer; verify unmodified startup and that settings, favorites, saved vehicles/outfits/loadouts/teleports, Spooner data, editable lists, and saves remain preserved.

Use trainer only in Rockstar-supported Story Mode. Never use it in GTA Online.

## Completion checks

- The game executable remained at `1.0.1013.20` with valid Rockstar Authenticode and SHA-256 `B65E7922F57171F35FE14AA4FC22F8C637285BE1D32F243CD3E285D34DD151F9`. Actual preflight reported zero selected path collisions, no running game/launcher processes and about 41 GiB free.
- `RUNE64.dll` is unsigned. The exact hash has significant third-party detections. `version.dll` and `socialclub.dll` still report Authenticode `HashMismatch`. Static PE inspection showed that the game imports `VERSION.dll` and `XINPUT1_4.dll`. The local `socialclub.dll` also imports `VERSION.dll`, `DINPUT8.dll` and `XINPUT1_4.dll`. That establishes shared DLL load paths. Whether the local `version.dll` loads ASIs or interferes with an intended loader remains unresolved. Local Defender status and detection events were inaccessible to this session. [Exact RUNE64.dll hash report](https://tools.malwaretips.com/file-scan/a2e13fce27f1bdc920aad71f43387b8ed4a7e0944b89edbcaa06aab2fe2c9937)
- Script Hook V staged runtime metadata matches `3725.0.1013.20`. A third-party Triage sample matches the three selected Script Hook V DLL hashes. The archive hash lacks a publisher match, and the historical developer URL redirected to the home page. [Script Hook V developer page](https://www.dev-c.com/gtav/scripthookv/) [Matching Triage binary metadata](https://tria.ge/260101-z616bawmdm/static1)
- RampageDev's 1.4E release states `1.0.1013.17`. Support for `1.0.1013.20` remains pending. The staged `Rampage.asi` matches the SHA-256 on the author's historical Nexus file listing. The locally downloaded Nexus archive matches the staged archive and its three executables match staging. Independent publisher hash evidence covers the ASI. [RampageDev release history](https://www.gta5-mods.com/scripts/rampage-trainer) [Nexus file hashes](https://www.nexusmods.com/gta5enhanced/mods/90?tab=files)
- RampageDev's Enhanced instructions list both `dinput8.dll` and `xinput1_4.dll`. Local metadata identifies the latter as the Enhanced ASI loader. The author recommends DirectStorageFix for Windows 11 and patches from December 2025 onward. The fix's developer documents `xinput1_4.dll` and scopes the fix to preventing DirectStorage from blocking writes to existing mod data on build `1.0.1013.17` or later. Startup and settings-write tests after security clearance should establish whether the fix is needed with the actual DirectStorage settings. The official GTA5-Mods CDN archive matched local DirectStorageFix 1.2 SHA-256 `24F6120B816C983F5FF05850809617F821878E0BA31CA3EEE65D0DC606160D4B` and its ASI matched staging. [RampageDev Enhanced requirements](https://www.nexusmods.com/gta5enhanced/mods/90) [alloc8or release](https://www.gta5-mods.com/scripts/directstoragefix)
- Windows Known Folder and registry Documents paths resolve to the same local folder. The Enhanced Rockstar Documents folder had no Profiles directory or recognized saves. Targeted Local/Roaming AppData, OneDrive Documents, Saved Games, ProgramData, installation-local and common platform locations yielded no verified Enhanced profile. No backup or completion record exists, and a new Story Mode profile cannot be confirmed without a normal session.
- The launcher and route changes add interactive authorization, an enable preview with destination paths and SHA-256 hashes, and a separate restore replacement prompt. The unified fixture suite passed 128 checks across shared engine, CLI, launchers, interruptions, sync, preflight and routing. No gameplay, runtime, real disable/re-enable or restore test has been run.

Start with the official platform's game-file verification for an entitled Enhanced installation. Verification can repair files or bring the build forward. Review the registered location and any update before applying repairs. If the platform cannot verify this folder, or unverified DLLs remain afterward, obtain an independently clean publisher-supported installation before launching. Recheck the resulting build and component compatibility. [Rockstar PC troubleshooting and file verification](https://support.rockstargames.com/articles/1yIMMXYwArdpjqwe6RDItY/gtav-pc-general-troubleshooting-installation-issues-crashes-freezes-poor-performance)

Once the base game is verified and safe, launch through its platform, select Story Mode, create a normal manual save or use Rockstar's Legacy migration flow, then close the game and launcher. Confirm the actual Enhanced profile and run **GTA V - Backup Game Saves.cmd** after recording that profile. Gameplay and rollback validation follow reviewed mod deployment. [Rockstar Story Mode migration instructions](https://support.rockstargames.com/articles/mmRgMVfuQC3xNzXK4Cq9b/migrating-your-story-mode-save-from-grand-theft-auto-v-legacy-to-grand-theft)
