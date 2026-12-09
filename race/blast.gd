extends Node3D

## ParticleExplosion1 is an opaque RGB fire atlas with a black key. It needs
## additive blending. ParticleSmoke1 supplies a separate density/alpha mask.
const FIRE := preload("res://race/art/ParticleExplosion1.png")
const SMOKE := preload("res://race/art/ParticleSmoke1.png")
const CAP := 384
const ATLAS_SHADER := """
shader_type spatial;
render_mode unshaded, BLEND, depth_draw_never, cull_disabled, shadows_disabled;
uniform sampler2D atlas : source_color, filter_linear;
uniform bool fire_layer = true;
varying vec4 cell;
void vertex(){cell=INSTANCE_CUSTOM;}
void fragment(){
	vec2 uv=cell.xy + (vec2(0.025) + UV * 0.95)*0.25;
	float index=floor(cell.x*4.0+0.5)+floor(cell.y*4.0+0.5)*4.0;
	float next=min(15.0,index+1.0);
	vec2 next_uv=vec2(mod(next,4.0),floor(next/4.0))*0.25+(vec2(0.025)+UV*0.95)*0.25;
	vec4 tex=mix(texture(atlas,uv),texture(atlas,next_uv),cell.w);
	if (fire_layer) {
		ALBEDO=tex.rgb;
		ALPHA=clamp(max(max(tex.r,tex.g),tex.b)*10.0,0.0,1.0)*cell.z;
	} else {
		ALBEDO=vec3(0.04);
		ALPHA=tex.a*cell.z*0.88;
	}
}
"""
var layers: Array[MultiMesh] = []
var draws := [[],[]]
var emitters: Array[Dictionary] = []
var light := OmniLight3D.new()

func _ready() -> void:
	for i in 2:
		var mesh := MultiMesh.new()
		mesh.transform_format = MultiMesh.TRANSFORM_3D
		mesh.use_custom_data = true
		mesh.mesh = QuadMesh.new()
		mesh.instance_count = CAP
		mesh.visible_instance_count = 0
		var batch := MultiMeshInstance3D.new()
		batch.multimesh = mesh
		batch.custom_aabb = AABB(Vector3.ONE*-20000,Vector3.ONE*40000)
		batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		batch.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		var shader := Shader.new()
		shader.code = ATLAS_SHADER.replace("BLEND","blend_add" if i==0 else "blend_mix")
		var mat := ShaderMaterial.new()
		mat.shader = shader
		mat.set_shader_parameter("atlas",FIRE if i==0 else SMOKE)
		mat.set_shader_parameter("fire_layer",i==0)
		mat.render_priority = 9-i
		batch.material_override = mat
		add_child(batch)
		layers.append(mesh)
	add_child(light)
	light.light_color=Color("#fad7b4")
	light.light_energy=0
	set_process(false)

func burst(at: Vector3, diameter: float, duration := 0.5, follow: Node3D = null, multiplier := 1.0) -> void:
	set_process(true)
	emitters.append({"pos":at+Vector3.UP*0.5,"scale":clampf(diameter/8.0,0.3,2.0)*multiplier,
		"frames":maxi(1,int(duration*32.0/2.5)),"tick":1.0,"follow":weakref(follow) if follow else null})
	light.global_position = at
	light.omni_range = diameter*multiplier
	light.light_energy=3

func spark(at: Vector3) -> void:
	add_particle(0,at,randf_range(0.45,0.8),0.11,0.1)

func add_particle(layer: int, origin: Vector3, start: float, life: float, scatter: float, anchor: WeakRef = null) -> void:
	set_process(true)
	if draws[layer].size()>=CAP:
		return
	var offset := Vector3(randf_range(-1,1),randf_range(-0.3,1.2),randf_range(-1,1))*scatter
	draws[layer].append({"pos":origin+offset,"age":0.0,"duration":life,"base":start,
		"anchor":anchor,"origin":origin,"spin":randf_range(-PI,PI),"rate":randf_range(-5,5)})

func _process(delta: float) -> void:
	var cam:=get_viewport().get_camera_3d()
	if not is_instance_valid(cam):
		return
	light.light_energy=maxf(0,light.light_energy-delta*36.0)
	for i in range(emitters.size()-1,-1,-1):
		var e := emitters[i]
		if e.follow:
			var part := e.follow.get_ref() as Node3D
			if is_instance_valid(part) and part.is_inside_tree():
				e.pos = part.global_position
		e.tick += delta*32
		while e.tick>=1 and e.frames>0:
			e.tick -= 1
			e.frames -= 1
			if e.follow:
				# ExplosionCar jets one flame and one smoke card per source tick.
				for layer in 2:
					var first := randi_range(1,16)
					var last := 16 + randi_range(10 if layer else 1,35 if layer else 30)
					add_particle(layer,e.pos,randf_range(1.4,2.4)*e.scale,float(last-first)/32.0,1.4*e.scale,e.follow)
			else:
				var low: bool = Campaign.state.settings.get("effects","medium") == "low"
				for n in (3 if low else 5):
					add_particle(int(n >= (2 if low else 3)),e.pos,randf_range(2.4,3.4)*e.scale,randf_range(0.22,0.34),1.5*e.scale)
		if e.frames<=0:
			emitters.remove_at(i)
	var camera_basis:=cam.global_basis.orthonormalized()
	for k in 2:
		var particles: Array=draws[k]
		for i in range(particles.size()-1,-1,-1):
			var p: Dictionary=particles[i]
			p.age += delta
			if p.age >= p.duration:
				particles.remove_at(i)
		for i in particles.size():
			var p: Dictionary=particles[i]
			var t: float=p.age/p.duration
			var phase:=minf(15.0,t*16.0)
			var frame:=int(phase)
			p.spin += p.rate*delta
			var size_factor: float=p.base*(1.0+3*t)
			var basis:=camera_basis*Basis(Vector3.MODEL_FRONT,p.spin)
			var pos: Vector3 = p.pos
			if p.anchor:
				var body := p.anchor.get_ref() as Node3D
				if is_instance_valid(body) and body.is_inside_tree():
					pos += body.get_global_transform_interpolated().origin - Vector3(p.origin)
			layers[k].set_instance_transform(i,Transform3D(basis.scaled(Vector3.ONE*size_factor),to_local(pos)))
			layers[k].set_instance_custom_data(i,Color(float(frame%4)/4.0,floorf(frame/4.0)/4.0,1.0-t*t,phase-frame))
		layers[k].visible_instance_count=particles.size()
	if emitters.is_empty() and draws[0].is_empty() and draws[1].is_empty() and light.light_energy <= 0.0:
		set_process(false)
