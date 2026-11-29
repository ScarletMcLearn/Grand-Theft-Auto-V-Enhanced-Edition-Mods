# Rampage 1.4E Story Mode controls

Deployment and launch are blocked. These controls come from the staged 1.4E README, Settings.json and Hotkeys.json. Runtime validation on GTA V Enhanced 1.0.1013.20 is pending.

| Action | Key |
| --- | --- |
| Open trainer | F5 |
| Move up or down | Up/Down or Numpad 8/2 |
| Change a value or cycle a list | Left/Right or Numpad 4/6 |
| Select | Enter or Numpad 5 |
| Back | Delete or Numpad 0 |
| Teleport to a map waypoint | F9, enabled in staged Hotkeys.json |
| Cursor key | X is assigned, with its toggle off in staged Hotkeys.json |

After approval and installation, start with these defaults. Keep the on-screen button hints and vehicle previews enabled. Change bindings in **Settings → Hotkey Manager** and verify them in a free-roam session. The staged vehicle-fix and creator toggles are enabled. Check their bindings in the menu before using them.

- Spawn and customize vehicles on demand. Use Favorites for quick access and Saved Vehicles for custom builds. The staged favorites list contains T20 and Adder.
- Use player options for health and armor, weapons or loadouts, and short bursts of movement changes. Clear wanted levels on demand. Leave persistent player, movement, and wanted-level effects off for missions.
- Save frequently visited locations in the trainer and use F9 for marked waypoints in free roam. Use weather and time controls between missions. Leave teleportation and world overrides alone during cutscenes and scripted objectives.
- After closing the game, use **GTA V - Backup Mods.cmd** before changing trainer settings. **GTA V - Restore Mods.cmd** lists verified snapshots and asks before replacing current data. Keep Story Mode progress separately with **GTA V - Backup Game Saves.cmd** once the Enhanced profile is verified.

## First gameplay check after approval

Start through the game platform, load Story Mode and confirm F5 opens Rampage. Check both keyboard layouts, then try the player, vehicle, teleport, time, weather and wanted-level options above in free roam. Save and load a separate slot, restart, check settings persistence, and run a regular mission with trainer effects off. Check `ScriptHookV.log`, the active loader log if present, and `RampageFiles\Logs` for initialization, build or write errors. Close the game and use the manager to disable and re-enable the profile before verifying settings and save preservation.
