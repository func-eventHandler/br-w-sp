extends Node3D

const BODYWORK := preload("res://vehicles/bodywork.gdshader")
const SHADOW := preload("res://vehicles/vehicle_shadow.gd")
const TEXTURES := "res://vehicles/textures/"

@export var reflection_cubemap: TextureLayered = preload("res://vehicles/textures/vehicle_reflection.png")
var paint_materials: Array[ShaderMaterial] = []
var damage_stage := -1
var rig: Node3D
var proxy: MeshInstance3D
var glow_materials: Array[ShaderMaterial]=[]
var glow_on := false
var horse_animation: AnimationPlayer
var track_material: StandardMaterial3D
var track_rate := 0.0
var track_top_speed := 1.0
var drill_bits: Array[Node3D] = []
var animate_wheels := true
var wheels: Array[MeshInstance3D] = []
var turret_mount := Basis.IDENTITY
var turret_forward := Vector3.FORWARD
var turret: MeshInstance3D
var tank_top: MeshInstance3D
var tank_rest := Transform3D.IDENTITY
var muzzle: MeshInstance3D
var sirens: Array[MeshInstance3D] = []
var effects
var shadow: MeshInstance3D
var rotors: Array[MeshInstance3D] = []
var lights: Array[MeshInstance3D] = []
var original_bases: Dictionary = {}
var rear_lights: Array[MeshInstance3D] = []
var spin := 0.0
var radius := 0.32

func assemble(spec: Dictionary, selected_skin: int) -> void:
	if is_instance_valid(rig):
		remove_child(rig)
		rig.free()
	if is_instance_valid(effects):
		effects.free()
	if is_instance_valid(shadow):
		shadow.free()
	paint_materials.clear()
	glow_materials.clear()
	glow_on=false
	damage_stage = -1
	proxy = null
	turret = null
	tank_top = null
	muzzle = null
	horse_animation=null
	track_material=null
	drill_bits.clear()
	track_rate=30.0 if spec.model=="BR5_Drill" else 6.0
	track_top_speed=maxf(1.0,float(spec.get("maxspeed",1)))
	animate_wheels=spec.model!="Autobot"
	sirens.clear()
	wheels.clear()
	rotors.clear()
	lights.clear()
	rear_lights.clear()
	original_bases.clear()
	var scene: PackedScene = load(spec.get("scene","res://vehicles/models/%s.fbx" % spec.model))
	rig = scene.instantiate()
	# The decompiler also exported Director's preview camera and studio light.
	for node in rig.find_children("*", "", true, false):
		if spec.model=="BR5_Horse" and node is AnimationPlayer:
			horse_animation=node
			for clip in node.get_animation_list():
				node.get_animation(clip).loop_mode=Animation.LOOP_LINEAR
		if spec.model=="Autobot" and node is AnimationPlayer:
			node.autoplay=""
			node.active=false
		if node is Camera3D or node is Light3D:
			node.free()
	var traffic: bool = spec.family == "Traffic"
	var preview := not (get_parent() is CharacterBody3D)
	if traffic and (selected_skin > 2 or spec.model == "ArmoredTruck"):
		selected_skin = 1
	var maps: Dictionary = spec.textures
	var skin: String = maps.get("skin%d" % selected_skin, maps.get("skin1", ""))
	var materials := {}
	for child in rig.find_children("*", "MeshInstance3D", true, false):
		var part := child as MeshInstance3D
		var part_name := str(part.name).to_lower()
		if "proxy" in part_name or part_name.ends_with("collision"):
			part.hide()
			if part_name.ends_with("proxy") or part_name.ends_with("collision"):
				proxy = part
			continue
		if spec.get("br3",false) and (part_name.ends_with("bumper2") or "spoiler" in part_name or "rims" in part_name):
			part.hide()
			continue
		if spec.model=="Tank" and part_name=="tankglass":
			# The whole turret and barrel are one exported mesh under the glass label.
			tank_top=part
			tank_rest=part.transform
		if (spec.model == "Tank" and "wheel_" in part_name) or part_name == "phasergtispoiler1":
			part.hide()
			continue
		if "wheel_" in part_name or (traffic and "wheels" in part_name):
			wheels.append(part)
			if str(spec.get("nowheels","false"))=="true" and (spec.model!="BR5_PanzerTruck" or not part_name.ends_with("f")): part.hide()
			radius = maxf(0.12, part.get_aabb().size.z * 0.5)
		if spec.model=="BR5_Drill" and "smalldrill" in part_name: drill_bits.append(part)
		if "rotor" in part_name or "propeller" in part_name:
			rotors.append(part)
		if traffic:
			if part_name.ends_with("autocannongun"):
				turret = part
			elif part_name.ends_with("muzzleflash"):
				muzzle = part
				muzzle.hide()
			elif "siren" in part_name:
				sirens.append(part)
				part.hide()
		original_bases[part] = part.basis
		for i in part.mesh.get_surface_count():
			var source := part.mesh.surface_get_material(i)
			var label := source.resource_name.to_lower() if source else ""
			if not materials.has(label):
				materials[label] = make_material(label, skin, maps, spec.family, preview)
			part.set_surface_override_material(i, materials[label])
			if label=="track": track_material=materials[label]
		if "lights" in part_name:
			part.visible = false
			if "rear" in part_name:
				rear_lights.append(part)
			else:
				lights.append(part)
	add_child(rig)
	if spec.model == "Police":
		# The playable cruiser has a baked light bar. The traffic cast supplies its flash planes.
		var patrol: Node3D = load("res://vehicles/models/PoliceTraffic.fbx").instantiate()
		for part in patrol.find_children("*Siren*","MeshInstance3D",true,false):
			var flash: MeshInstance3D = part.duplicate()
			rig.add_child(flash)
			flash.position.y -= 0.16
			flash.material_override = make_material("siren",skin,maps,spec.family,preview)
			flash.hide()
			sirens.append(flash)
		patrol.free()
	if turret and muzzle:
		# FBX exported the flash, stand and barrel as siblings. Director reparents the flash.
		var mount := turret.transform.affine_inverse() * muzzle.transform
		muzzle.reparent(turret, false)
		muzzle.transform = mount
		# Imported FBX may leave the Z-up conversion on the mesh node. Determine
		# the bore direction from its muzzle instead of assuming mesh-local -Z.
		var rest := turret.global_basis.orthonormalized() if turret.is_inside_tree() else turret.basis.orthonormalized()
		var local_up: Vector3 = rest.inverse() * Vector3.UP
		turret_forward = muzzle.position.slide(local_up).normalized()
		if turret_forward.length_squared() > 0.001:
			turret_mount = Basis.looking_at(turret_forward,local_up).inverse()
	var chassis := rig.find_child(str(spec.model), true, false) as MeshInstance3D
	var bounds := AABB(Vector3.ZERO,Vector3(2,1.4,4))
	if chassis:
		bounds = chassis.transform * chassis.get_aabb()
	shadow = SHADOW.new()
	add_child(shadow)
	shadow.configure(self,spec,bounds,preview)
	effects = preload("res://vehicles/vehicle_effects.gd").new()
	add_child(effects)
	effects.configure(self,spec,preview)

func set_reflectance(amount: float) -> void:
	for paint in paint_materials: paint.set_shader_parameter("reflection_amount",clampf(amount,0,2))

func make_material(label: String, skin: String, maps: Dictionary, family: String, preview: bool) -> Material:
	var file_name := skin
	var additive := false
	var alpha_cut := false
	if "wheel" in label:
		file_name = skin if family == "Traffic" else maps.get("wheels","wheels_texture.png")
	elif label=="track" and maps.has("track"):
		file_name=maps.track
	elif "light" in label:
		file_name = "rearlight_texture.png" if "rear" in label else "frontlight_texture.png"
		additive = true
	elif "rotor" in label:
		file_name = maps.get("rotor", skin)
		alpha_cut = true
	elif "engine" in label and maps.has("engine"):
		file_name = maps.engine
		additive = true
	elif "siren" in label:
		file_name = maps.get("siren", "policesiren_texture.jpg")
		additive = true
	elif "weapons" in label:
		var gun := StandardMaterial3D.new()
		gun.albedo_texture = preload("res://race/models/Weapons_Texture.png")
		return gun
	elif "effects" in label:
		var flash_material := StandardMaterial3D.new()
		flash_material.albedo_texture = preload("res://worlds/textures/Effects_Texture.png")
		flash_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		flash_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		flash_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		flash_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		return flash_material
	elif file_name != "":
		var body := ShaderMaterial.new()
		body.shader = BODYWORK
		body.set_shader_parameter("paint", load(TEXTURES + file_name))
		if maps.has("normal"):
			body.set_shader_parameter("normal_enabled",true)
			body.set_shader_parameter("detail_normal",load(TEXTURES+maps.normal))
		if maps.has("emission"):
			body.set_shader_parameter("light_map",load(TEXTURES+maps.emission))
			glow_materials.append(body)
		body.set_shader_parameter("reflection_map", reflection_cubemap)
		body.set_shader_parameter("reflection_amount",1.0 if family in ["Cars","Traffic"] or preview else 0.0)
		paint_materials.append(body)
		body.set_shader_parameter("gloss", 0.23 if family == "Traffic" else (0.3 if preview or "glass" in label else 0.36))
		return body
	var mat := StandardMaterial3D.new()
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if file_name != "":
		mat.albedo_texture = load(TEXTURES + file_name)
	if additive:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if alpha_cut:
		# Most Apache rotor texels are below 25% alpha. Alpha scissoring
		# erases the blurred rotor disc entirely.
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return mat

func update_parts(delta: float, speed: float, steer: float, angle: float, headlights: bool, braking: bool) -> void:
	if track_material and speed!=0.0:
		var ratio := speed / track_top_speed
		track_material.uv1_offset.x=fposmod(track_material.uv1_offset.x-delta*ratio*track_rate,1.0)
		for bit in drill_bits: bit.rotate_object_local(Vector3.FORWARD,deg_to_rad(5400.0)*ratio*delta)
	if headlights!=glow_on:
		glow_on=headlights
		for mat in glow_materials: mat.set_shader_parameter("lights_enabled",headlights)
	if horse_animation:
		var clip := "HorseIdle"
		var car=get_parent()
		if car is CharacterBody3D and car.dynamics and car.dynamics.contacts==0: clip="HorseAirborne"
		elif absf(speed)>12: clip="HorseGallop"
		elif absf(speed)>5: clip="HorseTrot"
		elif absf(speed)>0.4: clip="HorseWalk"
		if horse_animation.current_animation!=clip and horse_animation.has_animation(clip): horse_animation.play(clip,0.12)
	spin = fmod(spin - speed * delta / radius, TAU)
	for wheel in wheels:
		if not animate_wheels: break
		var steering := deg_to_rad(-steer * angle) if str(wheel.name).ends_with("F") else 0.0
		wheel.basis = Basis(Vector3.UP, steering) * Basis(Vector3.RIGHT, spin) * original_bases[wheel]
	for rotor in rotors:
		var n := str(rotor.name).to_lower()
		var axis := Vector3.UP if "top" in n else (Vector3.RIGHT if "back" in n else Vector3.FORWARD)
		rotor.basis = Basis(axis, 13.0 * delta) * rotor.basis
	var car := get_parent()
	if car is CharacterBody3D and car.model_id == "Police" and (car.player_controlled or car.has_meta("remote_peer")):
		for i in sirens.size():
			sirens[i].visible = headlights and (int(Time.get_ticks_msec()/156)+i)%2 == 0
		headlights = false
	if car is CharacterBody3D and car.get("stun_remaining") != null and car.stun_remaining > 0:
		headlights = int(Time.get_ticks_msec()/80)%2 == 0
		braking = not headlights
		for rear in rear_lights: rear.visible = braking
		for front in lights: front.visible = headlights
		return
	for part in lights:
		part.visible = headlights
	for part in rear_lights:
		part.visible = braking or headlights

func aim_tank(yaw: float) -> void:
	if is_instance_valid(tank_top):
		tank_top.transform=Transform3D(Basis(Vector3.UP,yaw),Vector3.ZERO)*tank_rest

func traffic_aim(point: Vector3, delta: float, firing: bool) -> void:
	if not turret:
		return
	if firing:
		var direction := turret.global_position.direction_to(point)
		if absf(direction.dot(Vector3.UP)) < 0.995:
			var rate := 0.3 if "ArmoredTruck" in str(turret.name) else 0.25
			turret.global_basis = turret.global_basis.orthonormalized().slerp(Basis.looking_at(direction)*turret_mount,1.0 - pow(1.0-rate,delta*32))
	else:
		turret.basis = turret.basis.orthonormalized().slerp(original_bases[turret],minf(1.0,delta*5))
	for i in sirens.size():
		sirens[i].visible = firing and (int(Time.get_ticks_msec() / 156) + i) % 2 == 0

func traffic_fire_direction() -> Vector3:
	return (turret.global_basis * turret_forward).normalized()

func traffic_flash() -> void:
	if muzzle:
		muzzle.show()
		muzzle.create_tween().tween_callback(muzzle.hide).set_delay(3.0/32.0)

func mount_position(fragment: String, fallback: Vector3) -> Vector3:
	var dummy := rig.find_child("*%s_Dummy" % fragment, true, false) as Node3D
	return dummy.position if dummy else fallback


func set_damage_stage(stage: int) -> void:
	if stage == damage_stage:
		return
	damage_stage = stage
	for paint in paint_materials:
		paint.set_shader_parameter("damaged", stage > 0)
		if stage > 0:
			paint.set_shader_parameter("damage_overlay", load(TEXTURES+"Damage%d_Texture.png" % stage))
