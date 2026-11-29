<!-- CODEX-HANDOFF:ACTIVE -->
# GTA V Enhanced Story Mode

## Goal
Finish launcher usability and controls independently of real deployment. Keep actual deployment and game startup blocked while security, compatibility or saves remain unresolved.

## Current evidence
- Local master and live GitHub master matched e1da8b6f8c0e8f14d9efcc709891f3fc8da0dbff at start.
- Actual executable is 1.0.1013.20 and Rockstar Authenticode Valid. RUNE64.dll is unsigned and its exact hash has third-party detections. version.dll and socialclub.dll show HashMismatch. PE imports confirm the game depends on VERSION.dll and XINPUT1_4.dll.
- No trusted exact Script Hook archive hash or Rampage 1.4E support for 1013.20 established yet. No verified Enhanced saves. No game/mod binaries executed.
- Launcher gaps: actual mutations lack interactive authorization and Restore lacks interactive replacement confirmation.

## Next
- Add opt-in interactive launcher flow while preserving explicit CLI arguments and existing guards. Test targeted launcher/route checks then unified suite.
- Write a controls reference from staged README and JSON, preview source synchronization, then request scoped filesystem/network access if needed for publication and operational sync.
- Keep unresolved approval record false. No game writes/launch. Handoff template and codex-health command unavailable at specified locations.
