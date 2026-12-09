extends Node3D

const CHARGE := 2.2
const BEAM := 5.0
const END := CHARGE + BEAM + 2.8
const Column := preload("res://race/orbital/column.gdshader")
const Rupture := preload("res://race/orbital/rupture.gdshader")
const Ejecta := preload("res://race/orbital/ejecta.gdshader")
const Voice := preload("res://race/spatial_voice.gd")
const CUES := [preload("res://race/orbital/designate.ogg"),preload("res://race/orbital/discharge.ogg"),preload("res://race/orbital/collapse.ogg")]
var track := Curve3D.new()
var satellite := Vector3.ZERO
var width := 1.0
var radius_scale := 1.0
var tint := Color.WHITE
var ignited := false
var packet: Dictionary
var authoritative := false
var attacker: WeakRef
var spec: Dictionary
var age := 0.0
var next_pulse := 0
var next_cue := 0
var column: ShaderMaterial
var rupture: ShaderMaterial
var fragments: ShaderMaterial
var dust: ShaderMaterial
var impact_card: MeshInstance3D
var impact: ShaderMaterial
var light := OmniLight3D.new()

func setup(data: Dictionary, normal: Vector3, shooter: Node3D, tuning: Dictionary) -> void:
	packet = data
	age = float(packet.age)
	width = clampf(float(packet.get("width",1.0)),0.2,5.0)
	radius_scale = clampf(float(packet.get("radius",32.0)),4.0,125.0)/32.0
	tint = Color.from_string(str(packet.get("color","258bff")),Color.DEEP_SKY_BLUE)
	for point: Vector3 in packet.get("path",PackedVector3Array([global_position])): track.add_point(point)
	satellite = track.get_point_position(0).lerp(track.get_point_position(track.point_count-1),0.5)+Vector3.UP*420.0
	ignited = age>CHARGE+0.45
	authoritative = shooter != null
	if shooter: attacker = weakref(shooter)
	spec = tuning.duplicate()
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	column = material(Column)
	rupture = material(Rupture)
	fragments = material(Ejecta)
	var beam := QuadMesh.new()
	beam.size = Vector2(44,420)
	var pillar := surface(beam,column)
	pillar.custom_aabb = AABB(Vector3(-580,-2,-580),Vector3(1160,1000,1160))
	column.set_shader_parameter("width_multiplier",width)
	impact = material(preload("res://race/orbital/impact.gdshader"))
	impact.render_priority = 97
	var flare := QuadMesh.new()
	flare.size = Vector2(64,64)
	impact_card = surface(flare,impact)
	impact_card.custom_aabb = AABB(Vector3(-33,-33,-33),Vector3(66,66,66))
	impact_card.position.y = 10.0*radius_scale
	impact.set_shader_parameter("radius_scale",radius_scale)
	var ground := PlaneMesh.new()
	ground.size = Vector2(94,94)
	var scar := surface(ground,rupture)
	var up := normal.normalized() if normal.length_squared()>0.2 and normal.y>0.4 else Vector3.UP
	scar.basis = Basis(Quaternion(Vector3.UP,up))
	scar.position = up*0.12
	scar.scale*=radius_scale
	var rng := RandomNumberGenerator.new()
	rng.seed = int(data.serial)
	scatter(PrismMesh.new(),fragments,176,rng)
	dust = material(preload("res://race/orbital/dust.gdshader"))
	dust.set_shader_parameter("smoke",preload("res://vehicles/textures/PartSlipSmoke1_Texture.png"))
	dust.render_priority = 96
	scatter(QuadMesh.new(),dust,48,rng)
	light.light_color = tint
	light.omni_range = 48.0
	light.shadow_enabled = false
	light.position.y = 5
	add_child(light)
	update_cues()
	update_visuals()

func material(shader: Shader) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.render_priority = 94
	mat.set_shader_parameter("strike_color",tint)
	mat.set_shader_parameter("seed_phase",float(int(packet.serial)%997)*0.013)
	return mat

func surface(mesh: Mesh, mat: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node

func scatter(mesh: Mesh, appearance: Material, count: int, rng: RandomNumberGenerator) -> void:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = mesh
	batch.instance_count = count
	batch.custom_aabb = AABB(Vector3(-40,-2,-40),Vector3(80,58,80))
	for i in batch.instance_count:
		batch.set_instance_transform(i,Transform3D.IDENTITY)
		batch.set_instance_custom_data(i,Color(rng.randf(),rng.randf(),rng.randf(),rng.randf()))
	var debris := MultiMeshInstance3D.new()
	debris.multimesh = batch
	debris.scale=Vector3.ONE*radius_scale
	debris.material_override = appearance
	debris.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(debris)

func update_visuals() -> void:
	# Shaders use seconds relative to impact, including the negative designation time.
	var t := age-CHARGE
	if track.point_count>1:
		global_position=track.sample_baked(track.get_baked_length()*clampf(t/BEAM,0.0,1.0))
	column.set_shader_parameter("upper_offset",satellite-global_position)
	for mat: ShaderMaterial in [column,rupture,fragments,dust]:
		mat.set_shader_parameter("seconds",t)
		mat.set_shader_parameter("beam_duration",BEAM)
	impact.set_shader_parameter("seconds",t)
	impact_card.visible = t >= -1.31 and t < BEAM+0.60
	light.light_energy = (11.0*exp(-maxf(0,t)*5.0)+3.0) * (1.0-smoothstep(BEAM,BEAM+0.4,t)) if t>=0 else smoothstep(-CHARGE,0,t)*0.8

func update_cues() -> void:
	var starts := [0.0,CHARGE,CHARGE+BEAM]
	while next_cue<starts.size() and age>=float(starts[next_cue]):
		var offset := age-float(starts[next_cue])
		var clip: AudioStream = CUES[next_cue]
		if offset<clip.get_length() and GameAudio.effects_enabled:
			var voice := Voice.new()
			add_child(voice)
			voice.start(clip,global_position,-3.0 if next_cue==1 else -5.0,70.0,5500.0,null,offset)
			voice.finished.connect(voice.queue_free)
		next_cue += 1

func advance(delta: float, arena) -> void:
	age += delta
	update_cues()
	update_visuals()
	if not ignited and age>=CHARGE:
		ignited=true
		arena.play_at("ExplosionLarge_SFX", track.get_point_position(0), -4.0, 70.0, 5500.0)
	if not authoritative or age<CHARGE: return
	var shooter = attacker.get_ref()
	if not is_instance_valid(shooter): return
	# The impact is one radial blast. Ten following half-second pulses also hit cars entering the column.
	while next_pulse<=10 and age>=CHARGE+next_pulse*0.5:
		var radius := float(spec.outer_radius) if next_pulse==0 else float(spec.outer_radius)*0.57
		var blast := {"inner_radius":minf(float(spec.inner_radius),radius),"outer_radius":radius,
			"blast_damage":float(spec.blast_damage) if next_pulse==0 else float(spec.sustain_damage)*0.5}
		for target in arena.rigs.keys():
			if target==shooter and target.get("player_controlled")!=true: continue
			if is_instance_valid(target) and target.health>0: arena.apply_blast(target,global_position,blast,shooter)
		for target in arena.props.keys():
			if is_instance_valid(target): arena.apply_blast(target,global_position,blast,shooter)
		next_pulse += 1
