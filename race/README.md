# Race and combat

Open `race/race.tscn` in Godot 4.7.2 and choose a track in the root inspector. The default grid is StreetLife1. Campaign code calls `configure(track_id, vehicle_id, loadout)` before adding the scene. The race reports the outcome through `result_ready` and reports the player's return or retry choice through `finished`.

On a cheat save, press **U** and open **Cheats** for mouse-aimed primary fire and damage hitcounters. **Weapons** configures each equipped slot independently. Hitscan guns support a ricochet count and a release volley limited by available ammunition. Explosive impacts, burn damage, knockback and electrical stun can also be applied to projectile hits.

## Editing content

| Change | Location |
| --- | --- |
| Event mode, time target, opponents, rewards, music and text | `race/data/events.json`, converted from TrackInfo and SharedData |
| Road, waypoint order, finish line, pickups and opponent start transforms | `worlds/layouts/<track>.json` |
| Per-vehicle equipment and ammunition clips | `race/data/loadouts.json`, converted from VehiclesData |
| Weapon damage, firing rate, charge, ammunition and blast radii | `race/data/weapons.json` |
| Prop health, material and blast settings | `race/data/destructibles.json` and `blasts.json` |
| Briefing duration and AI catch-up | Exported properties on the race scene root |
| Muzzle, barrel, charge and beam mesh offsets | `race/data/weapon_geometry.json` and `race/weapon_mount.gd` |
| Input assignments | Godot Project Settings, Input Map |

The race root tracks countdowns, objectives, finishes, prizes and respawns. `race_route.gd` projects cars onto adjacent authored waypoints to preserve progress on circuits that cross themselves. The AI compares cumulative waypoint numbers as in the original `[M] Vehicle AI States.update_AutoRace`. At 22 waypoints behind it gains 25 m/s of top speed and 0.03 acceleration gain. It keeps both boosts until it reaches one waypoint behind, then restores the car's configured values. The steering and corner-speed controller adapts those waypoints to Godot's vehicle solver.

## Weapons and audio

`combat_arena.gd` handles hitscan weapons, clips, damage and sound voices. `weapon_mount.gd` places meshes on the vehicle FBX primary and secondary dummy nodes. Director resets all weapon dummy scales to one in `[M] Vehicle Creation`. This matters on SpeedBoat, whose exported marker scale is 0.18065. Weapon models inherit each socket's position and orientation. Dual guns alternate their two original muzzle nodes. The AC130 has two additional auto-aim banks.

`ordnance.gd` owns each grenade, rocket, shell, mine or airstrike beacon. Rockets and cannon shells leave a separate ribbon in the world. The ribbon combines the original two RocketTrail textures and fades for 20 Director ticks after detonation. The burst renderer uses the explosion and smoke atlases for blasts. The road patrol and mounted guns call `mounted_shot` with their own muzzle transform.

`spatial_voice.gd` implements the linear near/far gain curve from `[PS] Sound.UpdateSurroundSound`. Godot pans each voice against the active camera. Ordinary gunfire, impacts and explosions use 20 m and 200 m radii. The moving airstrike jet uses 75 m and 300 m. Destructible-object explosions use the small, medium or large original recording according to their mesh radius, with far limits of 200, 600 and 1,400 m. A minigun starts its recorded burst when the first bullet fires after spin-up. Material IDs and random sample ranges come from `[M] Effect Manager.BulletHit`. The original references three plastic impact samples absent from the released sound cast. The port uses the default impact family for those contacts.

## Verification

From the project directory with Godot 4.4 available as `godot`:

```sh
godot --headless --editor --import
godot --headless --fixed-fps 60 --script res://tools/race/verify_combat.gd
godot --rendering-method gl_compatibility --fixed-fps 60 --resolution 800x450 --script res://tools/race/verify_combat.gd -- --capture
```

The rendered run checks all four boat mounts, six main guns, secondary weapon cues, material-specific hits, both residual projectile trails, F22 and AC130 combat, and rubberband hysteresis. It measures actual left and right channel energy through an audio capture bus and checks the half-amplitude distance. Screenshots go to `user://combat-checks`. Both commands exit nonzero on assertion failure.

`tools/race/import_race_data.py` and `import_meshes.py` rebuild the catalogs and weapon meshes from a LingoDecompilerExport directory. Reimporting overwrites edits to generated data. The five original Godot weapon and FX scripts from before the second effect pass and their two conversion scripts are retained in `tools/race/backup/weapons_v1`.
