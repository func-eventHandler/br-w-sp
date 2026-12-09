extends Node3D

const TEX := "res://vehicles/textures/"
const FLAME_SCENE := preload("res://vehicles/models/Nitro.fbx")
var visual
var driver
var flames: Array[Node3D] = []
var flame_size := 0.0
var smoke: CPUParticles3D
var tire_smoke: Array[CPUParticles3D] = []
var spray: Array[CPUParticles3D] = []
@export var wake_enabled := true
var wake_local := Transform3D.IDENTITY
var wake_model: MeshInstance3D
var wake_poses: Array[Transform3D] = []
var trail_draw: MultiMeshInstance3D
var trail: MultiMesh
var wake_age := PackedFloat32Array()
var time := 0.0
var emit_clock := 0.0
var next_wake := 0
var last_wake := Vector3.INF
var max_speed := 1.0

func configure(owner_visual, spec: Dictionary, preview: bool) -> void:
	visual = owner_visual
	driver = visual.get_parent() if not preview else null
	wake_model = visual.rig.find_child("*Wake",true,false) as MeshInstance3D
	if wake_model:
		wake_model.hide()
	if preview:
		set_physics_process(false)
		return
	max_speed = maxf(1.0,float(spec.maxspeed))
	for index in range(1,5):
		var mount := visual.rig.find_child("*Nitro%d_Dummy" % index,true,false) as Node3D
		if not mount:
			break
		var flame := FLAME_SCENE.instantiate() as Node3D
		for helper in flame.find_children("*","",true,false):
			if helper is Camera3D or helper is Light3D:
				helper.free()
		var additive := StandardMaterial3D.new()
		additive.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		additive.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		additive.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		additive.cull_mode = BaseMaterial3D.CULL_DISABLED
		additive.albedo_texture = preload("res://vehicles/textures/Nitro_Texture.png")
		additive.albedo_color = Color(1.5,1.9,2.6)
		for part in flame.find_children("*","MeshInstance3D",true,false):
			part.material_override = additive
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(flame)
		flame.position = _location(mount)
		flame.hide()
		flames.append(flame)
	var smoke_socket := visual.rig.find_child("*Smoke_Dummy",true,false) as Node3D
	smoke = _particles("Smoke_Texture.png",24,1.4,1.6)
	smoke.position = _location(smoke_socket) if smoke_socket else Vector3(0,1,-1)
	smoke.direction = Vector3.UP
	smoke.gravity = Vector3.UP * 1.5
	smoke.color = Color(0.31,0.31,0.31,0.8)
	if spec.family == "Cars" and spec.model != "Tank":
		var rear: Array[Node3D] = []
		for wheel in visual.wheels:
			if str(wheel.name).ends_with("B"):
				rear.append(wheel)
		for i in 4:
			if rear.is_empty():
				break
			var dust := _particles("PartSlipSmoke%d_Texture.png" % (i+1),10,0.65,1.2)
			dust.position = _location(rear[i % rear.size()]) - Vector3.UP * visual.radius
			dust.direction = Vector3.BACK
			dust.gravity = Vector3.UP * 0.8
			tire_smoke.append(dust)
	if wake_model:
		var tex_name: String = spec.textures.get("wake",str(spec.model).to_lower()+"wake_texture.png")
		var foam := StandardMaterial3D.new()
		foam.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		foam.cull_mode = BaseMaterial3D.CULL_DISABLED
		foam.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		foam.albedo_texture = load(TEX+tex_name)
		wake_model.material_override = foam
		wake_local = visual.global_transform.affine_inverse() * wake_model.global_transform if visual.is_inside_tree() else visual.rig.transform * wake_model.transform
		wake_model.top_level = true
		# The source leaves fifteen fading meshes on the water. Draw their
		# transforms and fade values as instances of the same authored mesh.
		trail = MultiMesh.new()
		trail.transform_format = MultiMesh.TRANSFORM_3D
		trail.use_custom_data = true
		trail.mesh = wake_model.mesh
		trail.instance_count = 15
		trail.visible_instance_count = 0
		trail_draw = MultiMeshInstance3D.new()
		trail_draw.multimesh = trail
		trail_draw.top_level = true
		trail_draw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var shader := ShaderMaterial.new()
		shader.shader = preload("res://vehicles/wake.gdshader")
		shader.set_shader_parameter("foam",foam.albedo_texture)
		trail_draw.material_override = shader
		add_child(trail_draw)
		wake_age.resize(15)
		wake_age.fill(1.0)
		wake_poses.resize(15)
		for i in [1,2]:
			var socket := visual.rig.find_child("*Splashes%d_Dummy" % i,true,false) as Node3D
			if socket:
				var splash := _particles("PartWaterSplash%d_Texture.png" % i,12,1.0,1.3)
				var spray_mat := ShaderMaterial.new()
				spray_mat.shader = preload("res://vehicles/water_spray.gdshader")
				spray_mat.set_shader_parameter("splash_atlas",load(TEX+"PartWaterSplash%d_Texture.png" % i))
				splash.material_override = spray_mat
				splash.position = _location(socket)
				splash.direction = Vector3(-0.55 if i == 1 else 0.55,0.7,0.55)
				splash.gravity = Vector3.DOWN * 3.0
				splash.initial_velocity_min = 4
				splash.initial_velocity_max = 6
				spray.append(splash)

func _location(part: Node3D) -> Vector3:
	var location := part.position
	var node := part.get_parent()
	while node is Node3D and node != visual:
		location = node.transform * location
		node = node.get_parent()
	return location

func _particles(file_name: String, count: int, life: float, size: float, host: Node3D = null) -> CPUParticles3D:
	var emitter := CPUParticles3D.new()
	emitter.emitting = false
	emitter.amount = count
	emitter.lifetime = life
	emitter.local_coords = false
	emitter.spread = 35
	emitter.initial_velocity_min = 0.7
	emitter.initial_velocity_max = 2.5
	emitter.scale_amount_min = 0.7
	emitter.scale_amount_max = 1.3
	var fade := Gradient.new()
	fade.colors = PackedColorArray([Color(1,1,1,0.55),Color(1,1,1,0)])
	emitter.color_ramp = fade
	var card := QuadMesh.new()
	card.size = Vector2.ONE * size
	var mat := StandardMaterial3D.new()
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = load(TEX+file_name)
	card.material = mat
	emitter.mesh = card
	emitter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if host: host.add_child(emitter)
	else: add_child(emitter)
	return emitter

func _physics_process(delta: float) -> void:
	if not is_instance_valid(driver):
		return
	time += delta
	var fraction: float = driver.health / maxf(1.0,driver.max_health)
	visual.set_damage_stage(3 if fraction <= 0 else (2 if fraction < 0.3 else (1 if fraction < 0.6 else 0)))
	var live: bool = fraction > 0 and driver.is_visible_in_tree()
	smoke.emitting = live and fraction < 0.3
	var effects_on: bool = Campaign.state.settings.get("effects","high") != "low"
	var skidding: bool = effects_on and live and driver._skidding and absf(driver.speed_mps) > 3.0
	for dust in tire_smoke:
		dust.emitting = skidding
	flame_size = move_toward(flame_size,1.0 if live and driver.boost_seconds > 0 else 0.0,delta*5)
	for flame in flames:
		flame.visible = flame_size > 0.001
		if flame.visible:
			var flicker := 1.15+0.15*sin(time*53.0)
			flame.scale = Vector3(1,1,1.4)*flame_size*flicker
	if wake_model:
		_step_water(delta,live and effects_on)

func _step_water(delta: float, live: bool) -> void:
	if not wake_enabled:
		for splash in spray:
			splash.emitting = false
			splash.hide()
		wake_model.hide()
		trail.visible_instance_count = 0
		return
	var speed: float = absf(driver.speed_mps)
	for splash in spray:
		splash.show()
		splash.emitting = live and speed > 1.0
		splash.speed_scale = clampf(speed / (max_speed*0.7),0.4,1.0)
	var above_water: bool = is_instance_valid(visual.shadow) and visual.shadow.visible
	var pose: Transform3D = visual.global_transform * wake_local
	if above_water:
		pose.origin.y = visual.shadow.global_position.y + 0.03
	wake_model.global_transform = Transform3D(pose.basis.scaled(Vector3.ONE * 1.2),pose.origin)
	wake_model.visible = live and above_water and speed > 0.5
	if wake_model.visible:
		emit_clock += delta
		if emit_clock >= 1.0/32.0 and pose.origin.distance_squared_to(last_wake) >= 0.7*0.7:
			emit_clock = fmod(emit_clock,1.0/32.0)
			last_wake = pose.origin
			wake_poses[next_wake] = pose
			wake_age[next_wake] = 0.0
			next_wake = (next_wake+1)%wake_poses.size()
	trail_draw.global_position = driver.global_position
	var count := 0
	for i in wake_poses.size():
		var age := minf(1.0,wake_age[i]+delta*32.0/15.0)
		wake_age[i] = age
		if live and age < 1:
			var sample := wake_poses[i]
			sample.origin -= trail_draw.global_position
			sample.basis = sample.basis.scaled(Vector3.ONE*(1.0+2.0*age))
			trail.set_instance_transform(count,sample)
			trail.set_instance_custom_data(count,Color((1-age)*0.7,0,0,1))
			count += 1
	trail.visible_instance_count = count
