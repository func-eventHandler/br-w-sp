extends Node3D
## The No Power sign: a car on top of the casino sign carrying the BRMP loadout that was never
## fixed, with its ammo crates that never run out either side.
##
## The weapons are the real BR5 HD models from race/br5hd (Parts.model): the Redeemer launcher on
## the roof, a pair of Fuel Air RPG launchers and the Energy Gun. The Nemesis itself is not in this
## build, so STAND_IN carries them; its BR4 weapon sockets come from race/data/mounts.json.
##
## Once in a while (every 10 to 60 minutes) the Redeemer goes off: the missile climbs away over the
## open sea and detonates far out of bounds, where it cannot touch anyone. The blast is a 2D
## mushroom cloud on the horizon (nuke_cloud.gdshader) and its sound arrives later, at the speed
## of sound. Only players on or near the island see or hear any of it.

const Parts := preload("res://race/br5hd/parts.gd")
const STAND_IN := "Rebel"
const SKIN := 1
## Seconds between launches.
const INTERVAL := Vector2(600.0, 3600.0)
## Players this close to the island see and hear the show.
const NEAR := 1500.0
## Where it goes off: this far out along BEARING (away from the map, over open sea).
const BLAST_DISTANCE := 6000.0
const BEARING := Vector3(0.62, 0.0, 0.78)
## Seconds from launch to detonation.
const FLIGHT := 18.0
## Real size of the cloud (m); drawn as a camera-facing card scaled to look this big that far away.
const CLOUD_SIZE := 4200.0
const CLOUD_LIFE := 50.0
const SPEED_OF_SOUND := 343.0
## The car is a statue three times normal size so it reads from the pier.
const SIZE := 3.0
const BULB_COLORS := [Color(1.0, 0.82, 0.35), Color(1.0, 0.3, 0.75)]

var arena
var car: Node3D
var redeemer: Node3D
var redeemer_round: Node3D
var pods: Array = []
var guns: Array = []
var crates: Array[Sprite3D] = []
var bulbs: MultiMesh
var bulb_count := 0
var frenzy := 0.0
## Seconds until the next launch.
var countdown := 0.0
var missile: Node3D
var missile_velocity := Vector3.ZERO
var missile_age := 0.0
var detonate_in := -1.0
var blast_at := Vector3.INF
var cloud: MeshInstance3D
var cloud_age := 0.0
var boom_in := -1.0
var boom_player: AudioStreamPlayer

## board: the sign board's front face in casino-local space (x half-width, bottom y, top y, z).
func setup(deck: Vector3, board: Rect2, face_z: float) -> void:
	name = "NemesisSign"
	arena = preload("res://race/combat_arena.gd").new()
	add_child(arena)
	car = Node3D.new()
	car.name = "Nemesis"
	add_child(car)
	car.position = deck
	car.scale = Vector3.ONE * SIZE
	var visual := preload("res://vehicles/vehicle_visual.gd").new()
	visual.name = "Visual"
	car.add_child(visual)
	var spec := preload("res://vehicles/vehicle_catalog.gd").resolve(STAND_IN)
	visual.assemble(spec, SKIN)
	var sockets: Dictionary = arena.mounts.get(STAND_IN, {})
	# Energy gun on the bonnet, Fuel Air RPG launchers either side, Redeemer on the roof.
	var gun := _mount("EnergyGun", sockets.get("primaryweapon1", [0.0, 1.0, -1.3]), 1.6)
	if gun:
		guns.append(_port(gun, "EnergyGunFire_Dummy", Vector3(0.0, 0.3, -1.0)))
	for key in ["secondaryweapon3", "secondaryweapon4"]:
		var pod := _mount("FuelAirRPGs", sockets.get(key, [0.8, 0.8, -0.1]), 1.3)
		if pod:
			pods.append(_port(pod, "FuelAirRPGsFire_Dummy", Vector3(0.0, 0.35, -0.8)))
	redeemer = _mount("Redeemer", sockets.get("secondaryweapon1", [0.0, 1.4, 0.2]), 1.8)
	if redeemer:
		redeemer_round = redeemer.find_child("*RedeemerMissile*", true, false)
	# Ammo pickups that never run out, one either side of the car.
	for side: float in [-1.0, 1.0]:
		var crate := Sprite3D.new()
		crate.texture = load("res://race/art/Ammo.png")
		crate.pixel_size = 6.0 / crate.texture.get_width()
		crate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		crate.shaded = false
		add_child(crate)
		crate.position = deck + Vector3(side * 8.5, 3.2, 0.0)
		crates.append(crate)
	_build_bulbs(board, face_z)
	countdown = randf_range(INTERVAL.x, INTERVAL.y)

func _mount(id: String, at: Array, size: float) -> Node3D:
	var part := Parts.model(id)
	if part == null:
		push_warning("No BR5 model %s" % id)
		return null
	car.add_child(part)
	part.position = Vector3(at[0], at[1], at[2])
	part.scale = Vector3.ONE * size
	return part

## The model's firing dummy if it has one, else a point ahead of it.
func _port(part: Node3D, dummy: String, fallback: Vector3) -> Node3D:
	var found := part.find_child("*" + dummy + "*", true, false) as Node3D
	if found:
		return found
	var port := Node3D.new()
	part.add_child(port)
	port.position = fallback
	return port

func _build_bulbs(board: Rect2, face_z: float) -> void:
	var points: Array[Vector3] = []
	var spacing := 1.3
	var x0 := -board.size.x + 0.9
	var x1 := board.size.x - 0.9
	var y0 := board.position.y + 0.9
	var y1 := board.position.y + board.size.y - 0.9
	var across := int((x1 - x0) / spacing)
	var up := int((y1 - y0) / spacing)
	# clockwise from the bottom left as seen from the front (the front faces -z)
	for i in up:
		points.append(Vector3(x1, y0 + i * (y1 - y0) / up, face_z))
	for i in across:
		points.append(Vector3(x1 - i * (x1 - x0) / across, y1, face_z))
	for i in up:
		points.append(Vector3(x0, y1 - i * (y1 - y0) / up, face_z))
	for i in across:
		points.append(Vector3(x0 + i * (x1 - x0) / across, y0, face_z))
	var bulb := SphereMesh.new()
	bulb.radius = 0.26
	bulb.height = 0.52
	bulb.radial_segments = 8
	bulb.rings = 4
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.vertex_color_use_as_albedo = true
	bulb.material = glow
	bulbs = MultiMesh.new()
	bulbs.transform_format = MultiMesh.TRANSFORM_3D
	bulbs.use_colors = true
	bulbs.mesh = bulb
	bulbs.instance_count = points.size()
	bulb_count = points.size()
	for i in points.size():
		bulbs.set_instance_transform(i, Transform3D(Basis.IDENTITY, points[i]))
	var view := MultiMeshInstance3D.new()
	view.multimesh = bulbs
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(view)

func _near() -> bool:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return false
	var at := camera.global_position - global_position
	return Vector2(at.x, at.z).length() < NEAR

func _process(delta: float) -> void:
	_light_bulbs(delta)
	for crate in crates:
		crate.scale = crate.scale.lerp(Vector3.ONE, minf(1.0, delta * 6.0))
	countdown -= delta
	if countdown <= 0.0:
		countdown = randf_range(INTERVAL.x, INTERVAL.y)
		if _near() and detonate_in < 0.0 and cloud == null:
			launch()
	_fly(delta)
	if detonate_in >= 0.0:
		detonate_in -= delta
		if detonate_in < 0.0:
			_detonate()
	_update_cloud(delta)
	if boom_in >= 0.0:
		boom_in -= delta
		if boom_in < 0.0 and _near():
			_boom()

func _light_bulbs(delta: float) -> void:
	frenzy = maxf(0.0, frenzy - delta)
	var step := int(Time.get_ticks_msec() / (45 if frenzy > 0.0 else 110))
	for i in bulb_count:
		var color: Color = BULB_COLORS[int(i / 3.0) % 2]
		var lit := (i + step) % 4 == 0 if frenzy <= 0.0 else (i + step) % 2 == 0
		bulbs.set_instance_color(i, color if lit else color * 0.28)

# ------------------------------------------------------------------ the Redeemer
## Fires now (the timer calls this; the debug toolkit's World page has a button for it).
func launch() -> void:
	if redeemer == null or missile != null:
		return
	missile = Parts.model("RedeemerMissile")
	if missile == null:
		return
	missile.scale = Vector3.ONE * 1.8 * SIZE
	var flame = arena.model("RocketFlame")
	if flame:
		missile.add_child(flame)
		flame.position.z = 1.0
		flame.scale = Vector3.ONE * 0.6
	var start := (redeemer_round if redeemer_round else redeemer).global_position
	if redeemer_round:
		redeemer_round.hide()
	missile.top_level = true
	add_child(missile)
	missile.global_position = start
	missile_velocity = (-car.global_basis.z.normalized() * 0.4 + Vector3.UP).normalized() * 45.0
	missile.look_at(start + missile_velocity, Vector3.UP)
	missile_age = 0.0
	detonate_in = FLIGHT
	blast_at = global_position + BEARING.normalized() * BLAST_DISTANCE
	blast_at.y = 0.0
	arena.play_at("BR5_RedeemerLaunch_SFX", start, -2.0, 60.0, 1500.0)
	frenzy = 3.0
	# the round is back on the rail the moment it leaves: the ammo never runs out
	get_tree().create_timer(1.2).timeout.connect(_restock)

func _restock() -> void:
	if redeemer_round:
		redeemer_round.show()
	for crate in crates:
		crate.scale = Vector3.ONE * 1.6
	arena.play_at("AmmoPickUp_SFX", car.global_position, -8.0, 20.0, 150.0)

## Climbs off the rail, then turns out to sea and keeps going until it is out of sight.
func _fly(delta: float) -> void:
	if missile == null:
		return
	missile_age += delta
	var goal := (blast_at - missile.global_position)
	goal.y = 0.0
	var heading := missile_velocity.normalized()
	var wanted := (goal.normalized() + Vector3.UP * 0.25).normalized()
	heading = heading.slerp(wanted, minf(1.0, delta * 0.5 * clampf(missile_age - 1.0, 0.0, 1.0))).normalized()
	missile_velocity = heading * minf(220.0, missile_velocity.length() + 25.0 * delta)
	var now := missile.global_position + missile_velocity * delta
	missile.global_position = now
	missile.look_at(now + missile_velocity, Vector3.UP)
	if missile_age > 16.0:
		missile.queue_free()
		missile = null

func _detonate() -> void:
	if not _near():
		return
	var camera := get_viewport().get_camera_3d()
	boom_in = camera.global_position.distance_to(blast_at) / SPEED_OF_SOUND
	var card := QuadMesh.new()
	card.size = Vector2.ONE
	cloud = MeshInstance3D.new()
	cloud.mesh = card
	cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var look := ShaderMaterial.new()
	look.shader = preload("res://roam/casino/nuke_cloud.gdshader")
	cloud.material_override = look
	cloud.top_level = true
	add_child(cloud)
	cloud_age = 0.0
	_flash()

## A brief white-out of the whole screen as the light arrives.
func _flash() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	var white := ColorRect.new()
	white.color = Color(1.0, 0.98, 0.92, 0.45)
	white.mouse_filter = Control.MOUSE_FILTER_IGNORE
	white.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(white)
	var fade := white.create_tween()
	fade.tween_property(white, "color:a", 0.0, 0.9).set_ease(Tween.EASE_OUT)
	fade.tween_callback(layer.queue_free)

## The card sits between the camera and the real blast point, scaled so it covers the same angle
## the real cloud would (closer than the far plane, so it always draws), and turns to face the camera.
func _update_cloud(delta: float) -> void:
	if cloud == null:
		return
	cloud_age += delta
	if cloud_age > CLOUD_LIFE:
		cloud.queue_free()
		cloud = null
		return
	var camera := get_viewport().get_camera_3d()
	cloud.visible = camera != null and _near()
	if not cloud.visible:
		return
	var eye := camera.global_position
	var centre := blast_at + Vector3.UP * CLOUD_SIZE * 0.5
	var distance := eye.distance_to(centre)
	var proxy := minf(1500.0, camera.far * 0.8)
	var k := proxy / distance
	var at := eye + (centre - eye) * k
	var facing := Vector3(eye.x - at.x, 0.0, eye.z - at.z).normalized()
	var side := Vector3.UP.cross(facing)
	cloud.global_transform = Transform3D(Basis(side, Vector3.UP, facing).scaled(Vector3.ONE * CLOUD_SIZE * k), at)
	var look := cloud.material_override as ShaderMaterial
	look.set_shader_parameter("t", cloud_age)
	look.set_shader_parameter("fade", 1.0 - smoothstep(CLOUD_LIFE - 15.0, CLOUD_LIFE, cloud_age))

func _boom() -> void:
	var audio = get_node_or_null("/root/GameAudio")
	if audio and not audio.effects_enabled:
		return
	if boom_player == null:
		boom_player = AudioStreamPlayer.new()
		boom_player.bus = &"Effects"
		boom_player.stream = load("res://audio/sfx/ExplosionLarge_SFX.ogg")
		add_child(boom_player)
	# far away: deep and rolling
	boom_player.pitch_scale = 0.45
	boom_player.volume_db = 0.0
	boom_player.play()
