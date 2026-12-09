# Vehicle editing and verification

Place `vehicle.tscn` in a level and set its vehicle ID, skin and player flag. The race and free-roam scenes use that same scene. `data/models.json` contains base geometry names, handling, health, mass, wheel parameters and camera offsets. `data/variants.json` contains original named presets and their overrides. `vehicle_catalog.gd` merges the two when a vehicle spawns. A skin of zero selects the preset's skin. Edit controls in Project Settings → Input Map.

## Driving

`vehicle.gd` owns player and AI input, health, upgrades, boat and flight controls. `car_dynamics.gd` integrates the car chassis and four suspension contacts. The ground solver uses Godot ray and motion queries, so only one system integrates the driver's position and rotation. Chassis mass properties come from integrating the signed tetrahedra of the released proxy mesh. The final swept collision shape uses the axis-aligned extents of that local proxy. Rounded corners in the original proxy can therefore touch surrounding geometry later than the port's box.

The principal sources are `[PS] Advanced Car`, `[PS] Physics`, `[M] Vehicle General States`, and the extracted vehicle settings in `SharedData.txt`. Source time units are 0.0333 seconds with four substeps. Gravity is 39.24 m/s². Drive force and yaw depend on grounded wheels and chassis orientation. The BR3 JavaScript reconstruction confirmed the acceleration, upright check and steering scheme. BR4 supplies the vehicle parameters and nitro boost. Releasing the handbrake restores preset tire grip by 0.1 per source tick. Tires retain lateral momentum during that recovery, and skid smoke and audio end when full grip returns. The increment follows the November 23 playtest adjustment.

Per-wheel render heights have 35/s exponential damping. The chase camera reads the interpolated chassis transform, retains the separate original position/yaw response fractions, and snaps its history after respawn. Camera interpolation requires `physics/common/physics_interpolation` in project settings. `set_grid_locked()` holds the complete chassis pose through countdown. `stop_motion()` clears linear and angular velocity and suspension history at a shop or teleport.

`vehicle_visual.gd` assembles imported meshes and skins. `vehicle_effects.gd` updates damage, exhaust and tyre effects. `vehicle_audio.gd` owns engine, surface, horn, impact, crash and siren voices. Damage below 60% plays a random original crash. Damage below 30% also plays the original glass sound with a ±4% pitch shift. Repairs make the thresholds available again.

## Flight, rewards and wrecks

Flight missions start with free steering. On a cheat save, Race and AI → Guide aircraft along course turns on course-relative motion and lateral steering across the route. Up dives, Down climbs and Shift adds the brake impulse from `[PS] Plane Track`. The script initializes `decGain` from the preset's `brakeGain`, applies both forward and braking impulses with a coefficient of two and sets the braking target to minus the forward limit divided by 1.1. The displayed wings ease toward ±25° of bank and ±15° of pitch. Enabling experimental mouse flight in a cheat save captures the pointer in flight. Escape releases it and F4 captures it again.

Holding N supplies nitro after collecting the Trophy in a normal campaign. The cheat save can toggle this unlock, invulnerability and unlimited ammunition independently during gameplay. Timed nitro pickups keep their own countdown. Finish-line braking uses the vehicle's brake input until it stops.

`wreck_sequence.gd` coordinates the player death in both the hub and races. The main shell receives the original 45,000-unit upward impulse, scaled by its vehicle mass. The camera tracks that shell at the original `ExplodingCar` preset's 65° FOV, 10.5 m distance and 2.55 m lift. Its orbit follows the shot in video3. The 0.1× slowdown lasts five real seconds, followed by a fade and respawn at 5.5 seconds. Camera orbit interpolation and detached fragment angular speeds approximate the video. Photo mode suspends this clock. The Effects atlas shader crossfades adjacent frames to keep the original 16-frame fire and smoke animations smooth in slow motion.

## Traffic

`roam/traffic.gd` streams authored lanes, speeds, masses and weapons. A bullet or physical hit releases waypoint guidance and gives the traffic body its current linear and angular velocity. Released police and armored trucks can continue turning their mounted gun and firing, flashing their lights and sounding a positional siren. The original Police Car script specifies the siren sample and its 20–200 metre falloff. The armored truck uses that sample as requested in playtesting.

`[M] Traffic Manager` selects one repair with a one-in-three chance for a severely damaged player, otherwise checks each equipped gun with zero clips for a one-in-three ammo drop. The fallback is $1,000 cash, from `Globals.txt` and `PickupEvents.txt`. Armored trucks drop ten cash items in a five-metre ring. Drops follow the downward ground query and appear 1.5 m above the hit, then pass through the same collection handler as other world pickups.

## Regression checks and measurements

From the project directory, run the project’s Godot executable with the following arguments. The November 24 playtest and network actor checks used Godot 4.7.2 stable.

```sh
godot --headless --fixed-fps 60 --script res://tools/vehicles/verify_motion.gd
godot --headless --fixed-fps 60 --script res://tools/vehicles/verify_playtest.gd
godot --headless --fixed-fps 60 --script res://tools/vehicles/verify_online_actors.gd
godot --headless --fixed-fps 60 --script res://tools/vehicles/profile_race.gd -- StreetLife1 1000
```

The 25 driving checks exercise a 27 cm sidewalk, transferred prop momentum, acceleration, drift release, grid lock, health sounds, truck mass, head-on traffic, patrol fire and cash collection. The playtest suite also exercises the campaign overrides, flight-mission controls, finish braking, a full race wreck, free-camera ownership of time and exiting a scene mid-wreck. In SpecialMissionAC130 the F22 reached 65.53 m/s, then slowed to 10.07 m/s after two seconds holding Shift. A half-second turn and climb produced 23.65° of bank and 12.22° of pitch. The Bullet350 shell rose approximately 3.3 m during the race wreck check.

The following measurements use the Bullet350 and Godot 4.4 stable on the development machine.

| Measurement | Previous suspension solver (v2) | Current solver (v3) |
| --- | ---: | ---: |
| Speed at 2 s on a flat road | 44.9 m/s | 45.0 m/s |
| Speed at 6 s | 52.4 m/s | 52.4 m/s |
| Peak vertical speed on a 27 cm curb | 3.24 m/s | 1.96 m/s |
| Peak chassis height on curb | 0.464 m | 0.395 m |
| Peak pitch on curb | 3.47° | 1.83° |
| 50 kg prop speed just after strike | 171 m/s | 40.1 m/s |
| StreetLife1 median / 95th percentile frame time near 13 s | 156 / 813 ms | 2.95 / 5.49 ms |

The StreetLife1 timings measure wall time between headless frames with a four-car grid, a fixed 60 Hz step and live scenery. A 640 ms frame contained 606 ms of convex sweeps, with wheel rays accounting for under 1 ms. The port uses box sweeps and batches each prop's reaction impulses per physics tick. The same 1,000 simulated frames, including scene construction, completed in 54.21 s before and 4.86 s after. These measurements isolate simulation cost. Rendering, hardware, world content changes and live input can change observed frame times.

A separate graphical StreetLife1 run used the Compatibility renderer on integrated AMD Radeon Graphics at 800×450, with VSync disabled. The first 1,000 fixed frames took 12.63 s including 1.37 s of scene construction. Medians across each 100-frame window ranged from 9.87 to 12.75 ms. The first window peaked at 86.34 ms and the rest at 29.46 ms.

With countdown locking enabled, all three AI opponents finished StreetLife1 (101.28 s) and RedCanyon2 (118.65 s). The race's out-of-bounds/stuck recovery remained active, with one to two recoveries per opponent on StreetLife1 and one to four on RedCanyon2. A 14° ramp test produced 0.73 s of airtime and a successful landing. Exact Shockwave contact trajectories and renderer frame pacing lack a synchronized original recording for comparison.

The pre-suspension controller is stored at `tools/vehicles/backup/vehicle_before_suspension.gd.txt`. The pre-v3 pair is stored at `tools/vehicles/backup/physics_v2/{vehicle.gd,car_dynamics.gd}.txt`. Restore the matched pair together in a separate test copy when comparing the solvers. The source extraction remains in its original location.


## Online actors

The online game root binds `multiplayer/actors/observer.gd` after its arena and car exist. The observer transmits fifteen JSON-compatible pose snapshots per second. Each remote car reuses the released vehicle model, skin and weapon assemblies. The receiver interpolates position and rotation, animates the wheels, and displays the peer's name and color from the room roster. The hub minimap follows the peer until room departure. Race ranking can retrieve the car with `game.observer.get_peer_car(id)`.

Each driver advances their own suspension, drivetrain and chassis. Layer 13 exposes the remote hull to weapon queries and human-to-human collision sweeps. For each driver pair, the peer with the lower stable ID calculates the contact using both cars' relative contact velocity, angular inertia and friction. Both owners apply the impulse to their own car. Each impulse carries a sequence number and both vehicle generations. The pair waits for acknowledgement before solving another impact. The maximum transferred change in speed is 40 m/s per owner. Horns, impact sounds, tire smoke, exhaust flames and engine smoke follow the remote car.

The shooter sends reliable `car_hit` requests to the owning peer, which enforces the party's friendly-fire setting. The room authority can send `car_npc_hit` for its race opponents, armed traffic and defenses. Those vehicles can target drivers throughout the room. Remote projectiles and explosions play locally as visual effects. Wreck notifications carry a generation number so late hits from an earlier life are discarded. The session trusts the shooter's reported hit and the pair resolver's bounded contact impulse.

Run `godot --headless --fixed-fps 60 --script res://tools/vehicles/verify_peer_contacts.gd` from the project directory to exercise two independent Godot physics worlds with serialized loopback packets. A Bullet350 approaching a parked Bullet350 at 52 m/s produced one impulse packet. The parked car reached 15.72 m/s and moved 19.42 m during the test. The fixture also checks replay rejection, party and NPC damage, horns, skids, nitro and damage smoke. Internet latency and packet-loss behavior require a separate network playtest.

The original race pause uses Retry, Resume and Quit from the interface cast. Offline races pause simulation. In an online race the page suspends local driving input and leaves the shared clock running. Wreck and detonator cameras preserve the online simulation speed. Photo mode can reposition the local camera during online play.

## BR3 bonus cars

The Safehouse and toolkit include Giant, Jumper, DX Turbo, Viral, GT Blaze, Inferno 66 and Panther V8. They use their supplied BR3 handling, equipment, wheel atlas, individual shadows and four paint skins. The stock front and rear Bumper1 meshes are visible. Bumper2 bodykits, optional spoilers and alternate rims are hidden. The bonus garage shares the first preview bay and keeps the original fifteen-car campaign achievement intact. Run `tools/vehicles/verify_br3_cars.gd` to check all 28 combinations.

## BR5 HD vehicles and equipment

The safehouse and toolkit include 32 bonus vehicles from the staged BR5 HD car export. Each uses a `BR5_` ID so saves can distinguish it from the BR4 and BR3 versions. The existing Taxi keeps its original ID. Vehicle stats, skins and default equipment live in `vehicles/data/models.json` and `vehicles/data/variants.json`. The converted GLBs include the original wheel positions and equipment sockets. The Horse uses a character controller with a jump on drift and five animation clips.

The fitting bay and toolkit list 33 BR5 weapons. Use the usual primary and secondary controls for ordinary guns. The secondary trigger activates a BR5 special equipped as the main secondary. **V** also activates installed specials when a second weapon shares the channel. In a roof turret, aim with the mouse or steering keys, fire with the primary or secondary trigger, and press Esc to return to the car. This action is named `br5_special` in the input map. BR5 guns of the same ammo type share ammunition on the vehicle. Special weapons have individual activation periods and cooldowns. While guiding a missile, mouse movement or the driving keys change its heading and pitch. Esc returns to the vehicle. Hold drift to boost a DFA missile.

The runtime assets live under `vehicles/models/br5hd`, `vehicles/textures/br5hd`, `worlds/wrecks` and `race/br5hd`. The weapon code reads the imported projectile, turret and blast values in `race/br5hd/source_rules.json`. The Horse uses the port's shared ground shadow because the Unity pack has no Horse shadow atlas.

The original port settings for all 32 BR5 cars are in `tools/br5hd/backup/pre_handling_tune/`. The `tune_for_br4` function in the importer adapts acceleration, braking and steering to the BR4 solver. The Horse keeps its dedicated motor. The importer bakes a uniform 1.075 scale into car geometry, sockets, animation and wrecks.

To regenerate from the original exports, run `python tools/br5hd/import_pack.py EXPORT_FOLDER UNITY_ASSETS` from the project root with Python, NumPy, Pillow and FFmpeg installed. The first path is the folder containing `VehicleData.txt` and `Cars/3D`. The second is the Unity export's `Assets` directory. The script selects vehicles using the staged chassis proxy files and the explicit Taxi exclusion. Regeneration replaces the BR5 catalog entries and converted assets.
