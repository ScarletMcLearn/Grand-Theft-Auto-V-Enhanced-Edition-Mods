<!-- CODEX-HANDOFF:ACTIVE -->
# Release handoff

## Goal
Finish PR #1 merge/release preparation; retain actual deployment block unless independent runtime, security, and save evidence exists.

## Current evidence
- Local branch `phase6b-restricted-deployment` is clean at tested `84a04f883395e87732a8904c1f72aaba7659cce3`.
- PR #1 is open draft, targets `master`, head matches tested commit, merge state `CLEAN`; only source/manifests/docs/scripts changed, no binary/archive paths.
- Review found approval policy starts `approved: false`; actual routes require exact operational root, approval evidence, hashes, signed reviewed existing candidates, closed processes, disk, and explicit authorization for mutations.
- Actual game: `GTA5_Enhanced.exe` version 1.0.1013.20, valid Rockstar signature, SHA-256 `B65E7922F57171F35FE14AA4FC22F8C637285BE1D32F243CD3E285D34DD151F9`.
- Blockers: `RUNE64.dll` unsigned; `socialclub.dll` and `version.dll` signature status `HashMismatch`. Security provenance unresolved; no actual deployment or game launch.
- Existing README says stale 106 test count / pre-merge candidate. Update release evidence after merge to user-provided 127 checks/run × 3, 26 staged files, and restrictions. Do not claim fresh tests.

## Next
1. PR merged normally. Permanent checkout switched/pulled to `master`; merge commit is `7bae671b877c79567195e3847e362a0fcf4c7768` and matched `origin/master` before documentation update.
2. Added uncommitted `Documentation/RELEASE_READINESS.md`; it records evidence, exact security blockers, no-go status, commands, and future test checklist. No source logic changed; do not rerun regression solely for doc record.
3. Launcher paths verified: all ten exist directly under `G:\Games`; their `%~dp0` routing reaches operational `Scripts\Manage-Mods.ps1`. Operational key files match source. No known save candidate had recognized saves; read-only `BackupGameSaves -WhatIf` blocked as intended.
4. Commit/push only release-readiness documentation (never `.agent/HANDOFF.md`), then final source/remote match + clean check. Mark this handoff complete.
