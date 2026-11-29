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
- Existing `version.dll` is therefore a material loader conflict. Do not replace, remove, patch, or route around it.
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
