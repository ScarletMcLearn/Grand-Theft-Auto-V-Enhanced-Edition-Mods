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
1. Mark PR ready and merge with normal GitHub rules; update permanent checkout to `master`, pull, compare `HEAD` with `origin/master`, clean status.
2. Add concise release-readiness documentation; no source logic changes unless evidence identifies material defect.
3. Verify operational launcher hashes/status, focused save discovery only, then report NO-GO with exact blockers and dry-run commands.
