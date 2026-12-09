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
