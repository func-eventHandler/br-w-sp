# Worlds and vehicle rendering

Open `world.tscn`, set **Preview Layout** to `StreetLife1` or `WorldCityDay`, and run the scene inside a viewport with a Camera3D. The campaign creates this scene and supplies the camera.

## Edit a course

Each JSON file in `layouts/` describes one authored course or open world. Positions use metres. X points east, Y up and negative Z north. Each `tiles` entry holds the mesh name, its position and a decoration flag. Decorative tiles have no collision or AI waypoints. The ordered `route` gives the AI line. `markers` stores each original Director ID with its list of placements as `[x, y, z, quaternion_x, quaternion_y, quaternion_z, quaternion_w]`. Open-world layouts also include named traffic paths.

The 49 course layouts come from the corresponding event tables. The daily events reference existing courses through `environment.json`. Director's BuildTileAIPath tries the specified direction, then the reverse. Where neither path exists, the port preserves Director's single centre waypoint. Open worlds have independent marker and traffic networks.

Meshes are grouped into reusable glTF binary files under `geometry/`. The converter preserves positions, normals, UVs and the second UV set used by baked lighting. `world.gd` assigns the day or night textures and builds collider shapes from the meshes. Shared material names encode the diffuse atlas, baked atlas and transparency mode. Each part remains a separate Godot mesh. `props.json` gives mass and pinning behavior for repeated scene objects.

## Rebuild converted assets

With Python and NumPy installed, run `python tools/worlds/convert_worlds.py "D:/Games/BR4-workplace/br4/LingoDecompilerExport"` from the Godot project folder. Substitute the path to your extraction. This overwrites the generated layouts, mesh libraries, ambience and texture copies. Make durable rule changes in the converter before regeneration.

World data comes from `World*Data.txt`, `Track*Data.txt`, each event's `CreateTile` entries, `TrackInfo.txt`, and the FBX files for the regional worlds, tile sets and shared Objects and Skyboxes. `[M] Tile Handlers.ls` defines local route reversal, object quaternion conventions and the treatment of non-race scenery.

## Rendering and defenses

`surface.gdshader` multiplies source diffuse textures by their baked lighting. `sky_surface.gdshader` composites the source sky atlas near the far fog colour. The camera copies positive altitude into sky parallax as in `[PS] Camera.ls`. Water motion, night lighting, fog, cutout edges and sky blending approximate Director's renderer. The port uses Godot physics, distance culling and preassembled level geometry. The original streamed grid, dynamic reflection render texture, render-to-texture shadow casting and per-part Director blend modes are not reproduced exactly.

`defenses.gd` attaches original weapon meshes at the offsets in `defense_mounts.json`. The world scene inspector exposes the mounted-gun and SAM switches. Both defenses default on in this port. Settings.ini set MountedGuns=0 in the original release. Hub SAMs target helicopters at 150 metres, and course SAMs have a 350-metre attack radius. Rockets have a fixed launch direction and expire after three seconds, matching `[PS] Sam Rocket.ls`.

`vehicles/vehicle_visual.gd` controls traffic collision-helper visibility and vehicle material bindings. Police and armored traffic have independent siren, barrel and muzzle flash nodes. `vehicles/vehicle_shadow.gd` uses the original individual vehicle shadow sprites, the shared traffic sprite, and the size overrides in Globals.txt. Moving shadows project straight down onto fixed scenery on collision layer 18, including under airborne and physically displaced vehicles. They skip vehicle bodies, prop colliders and the other vehicle rigs. Isolated previews draw the shadow at the vehicle’s feet. Body and glass sample a native six-face Cubemap generated from Reflection_Texture.png using the world-space reflection vector. Replace reflection_cubemap in the visual inspector to customize it. Its highlights move with camera angle. The optional live render-to-texture reflection from `[PS] Car Reflection.ls` is a separate effect.


## Vehicle effects and wrecks

Vehicles use the shell, wheels, glass and sockets retained in the supplied FBX files. The Tank’s separate wheel helper meshes and PhaserGtiSpoiler1 are hidden. The Phaser export contains no separate front or rear kit mesh. Damage1 and Damage2 apply below 60% and 30% health. Severe damage emits Smoke_Texture at the original smoke socket. Rear-wheel slip uses the four authored slip-smoke images. During either kind of boost, the Nitro mesh and its additive texture appear at the vehicle’s Nitro1 through Nitro4 sockets wherever present.

Each boat uses its own foam mesh and texture. The moving trail uses a MultiMesh with up to fifteen samples. Hull spray uses the two source splash textures. The trail pauses at a stationary stern to avoid overdrawing coincident foam. The Apache's front and tail rotors use alpha blending to preserve partially transparent blades.

Wreckage comes from Debris.fbx or the actual vehicle rig. Use the convert_wrecks.py script alongside convert_worlds.py to regenerate the 37 debris collections. ObjectsEffects in SharedData.txt determines whether a prop leaves a burned shell or disappears with a wood or dust particle burst. Landmarks use the named regional Destroyed model and restore it from campaign progress when a region reloads. Debris impulses and lifetimes use Godot physics.

To regenerate the six-face reflection resource after editing the supplied panorama, run Godot with `--headless --path . --script tools/vehicles/build_reflection_cube.gd`. Godot’s Cubemap importer reads the six horizontal faces in vehicle_reflection.png and packages them as a mipmapped, lossless layered texture.
The world and event transparent atlases use continuous alpha, including the shadow below Jungle’s oil rig and shades in tunnel geometry. The opaque materials that share those atlases use their original opaque assignments. The vehicle reflection atlas stores faces in Godot’s left, right, bottom, top, front, back import order.

Shop visits retain the loaded region and its traffic. The Safe House camera follows the authored bay with the MimicSoft interpolation from SharedData. WorldShopEvents and WorldEvents supply the marker, vehicle switch and travel fade timings in frontend/main.gd and roam/roam.gd. The City harbor starts the SpeedBoat in Jungle. Fast travel to its Safe House starts the selected car.

Nuclear detonators use the 15 regional camera dummies and a six-second cutaway. World and race detonations stagger damage by 70 milliseconds per target and use five seconds of impact time. Regenerate their original tile membership with `python tools/worlds/convert_detonators.py PATH_TO_LingoDecompilerExport`. Custom events without serialized original parent tiles use a 125-metre radius. Mounted guns and SAM sites use the ten-pickup ring from MountedWeaponSpawnItem, at seven and 12.5 metres respectively.

## Seamless free roam

With **Seamless Roam** on (`seamless_roam` in `campaign/build_settings.gd`, on by default), free roam loads the layout `WorldRoam`, which holds all five regions in one world, instead of loading one region at a time. Online games keep the separate regions. Run `python tools/roam_merge/merge_roam.py` from the project folder to generate it, then let Godot import the new files. The script needs NumPy and SciPy. It reads the regional `World*.glb`, layouts, traffic and detonator data and writes `geometry/Roam*.glb`, `layouts/WorldRoam.json`, `campaign/data/WorldRoam_traffic.json`, `roam/detonator_targets_roam.json` and `roam_regions.json`.

- **City** stays at the origin.
- **Industrial** sits at (-2825.5, -0.8, 297.5). Its eastern mountain is the same mountain as the City's western ridge, so each copy is cut at x = 150.
- **Desert** continues the City's south pier. The pier and the Desert causeway are bent into a single ramp that climbs from 28.6 m to 93.1 m.
- **Snow** is turned by -20.5° and raised 50 m. This makes its tunnel tube carry on from the dead end of the City tunnel in the north-east headland. `tools/roam_merge/filler.py` creates the terrain that buries the tubes and runs from the base of the island's cliffs down to the sea. It uses `roam_terrain.gdshader`.
- **Jungle** is reached by boat. At the end of the City harbour pier, the car changes into a speedboat in the same way as at the Industrial docks.
- A single uniform sea replaces the five regional seas. Invisible walls are removed only where they would block one of the new routes.

Toll gates for locked regions stay closed. A marker by each gate shows the unlock requirement. In `roam/roam.gd` the current region follows the car, using the grid in `roam_regions.json`. When the region changes, `world.set_region()` crossfades the fog and background colour and swaps the skybox and ambience, while the music and minimap change as well. `worlds/roam_space.gd` converts positions between region and world coordinates. The minimap uses it to keep its original art, and saves use it to carry checkpoints between the two modes. Fast travel moves the car instead of loading a new region.

### No Power casino resort

`roam/casino/` adds a luxury casino resort on its own island in the open sea between the Desert and
the Jungle, out toward the ocean. It is built in code when free roam loads (no imported assets) at
`casino.gd` `ROAM_ORIGIN` (2950, 0, 450), and exists only in the seamless world. Boats leave the
Jungle's walled sea through a gap: `casino.gd` frees the colliders of the boundary wall sections
`04_01` and `05_01_WorldJungleInvisibleWall` (x 2900 to 3400, z -50).

- The island has a shore radius of about 240 m. A 100 m pier ends about 70 m past the beach in deep
  water. `CasinoBoatToCar` / `CasinoCarToBoat` are ordinary switch markers at the pier head that
  `casino.gd` adds to `world.markers` before `locations.gd` builds its places.
- A palm-lined boulevard with gold lamp posts runs from the pier to a fountain roundabout and the
  casino. Behind the casino stands a glass-and-marble hotel tower with a rooftop helipad. The pool
  deck (loungers, umbrellas, bar) is to the west, and two yachts are moored at the pier.
- The building is sized for cars: a 24 m entrance, a drive-up bay at the roulette wheel
  (`CasinoRoulette` marker, place type `casino`) and an outside ramp to the roof.
- `roulette.gd` is a single-zero wheel with a betting screen. Stakes are $1,000 to $50,000.
  `Campaign.state.casino_net` records the house result, and the $1,000,000,000 trophy ignores
  casino winnings.
- `mesh_kit.gd` + `casino.gdshader` draw flat-shaded geometry that samples WorldStreet atlas cells
  (UV2.x) and neon glow (UV2.y). Palm trunks collide; fronds are in a separate mesh without
  collision.
- `nemesis_sign.gd` puts a car three times normal size on a deck above the sign. Every 13 s it
  fires the BR5 HD weapons (`race/br5hd/parts.gd`) as a show: a FuelAirRPGs volley with
  delayed-fuse airbursts, two pairs of EnergyGun orbs, and a steered Redeemer missile that
  airbursts as a nuke out toward the Jungle. It then reloads from ammo pickups that are always
  there. Nothing takes damage, because it uses its own private `combat_arena` instance. The
  Nemesis car is not in the game yet, so `STAND_IN` (Rebel) carries the weapons at its mount
  points. The show only runs when the camera is within 2.5 km.
- Developer checks: `tools/roam_merge/play_test.tscn` (spec keys `call: "roulette" | "spin" |
  "leave" | "sign"`, `cam`/`look`, `throttle`) and `tools/roam_merge/shot.tscn` (`casino`, `ortho`).

### Sunshine City (Burnin' Rubber 1)

Burnin' Rubber 1's Sunshine City track joins the casino island on its east side. A marble causeway
runs from the east lawn onto its dune beach. The tile is `geometry/Br1Sunshine.glb` at (3395, 5, 450),
turned 180° so the bridge loop points out to sea. It is raised 5 m so BR1's water line meets the
shared sea. `merge_roam.py` adds the tile when the GLB exists, and `casino.gd` (`SUNSHINE_AT`,
`SUNSHINE_YAW`) holds the same numbers. Sunshine City is neutral ground like the island
(`Casino.neutral`), so a locked Jungle never triggers the trespass rule there.

- Source: a Lingo Decompiler export of BR1's `Data/SunshineTrackData.cct` (FBX + Text + Bitmaps).
  Run `python tools/br1/convert_sunshine.py EXPORT_DIR` to rebuild. It reads the ASCII FBX
  (`tools/br1/fbx_ascii.py`) and converts Z-up to the port's axes. Light map coordinates come
  from the `SunshineLightmap` text member, and each material's light map from BR1's
  `SunshineEvents` (`AssignTexture`).
- Dropped from the roam copy: BR1's sky, far water, boat reflections and the reverse-direction
  arrows. `Br1SunshineRace.glb` (water, background sail boats, invisible walls) is loaded only
  by the race. Foliage has no collision. `trk_invfloor` stays as an invisible floor.
- The Sunshine Cup (`roam/casino/sunshine_cup.gd`) is three laps of BR1's own 249 waypoints
  (`layouts/Br1Sunshine.json`) against three AI cars, to BR1's Sunshine music. Its marker,
  `CasinoSunshine`, is on the lay-by beside the causeway. `main.gd` `start_casino_race` runs it
  like an editor track. A win pays $50,000 plus any cash collected, and the player returns to roam.
- Developer check: `tools/br1/race_check.tscn -- OUT_PREFIX [seconds]` runs the race with the AI
  and saves screenshots.
