extends MeshInstance3D
## One reusable effect per mount. The strip and both endpoint flares share a draw call.
const SHADER := preload("res://race/defense/energy_shot.gdshader")
const ATLAS := preload("res://race/br5hd/textures/AdditiveEffects_Texture.png")
const PLASMA := preload("res://race/br5hd/textures/EnergyBall_Texture.png")
static var ribbon: ArrayMesh
var material := ShaderMaterial.new()
var electric := false
var elapsed := 0.0
var lifetime := 0.1
var phase := 0.0

func configure(is_electric: bool, tint: Color) -> void:
	electric=is_electric
	if not ribbon:
		var surface:=SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		# UV spans one strip. UV2 selects the trunk, fork, head or muzzle.
		var base:=0
		for kind in 4:
			var steps:=32 if kind<2 else 1
			for i in range(steps+1):
				var t:=float(i)/steps
				for edge in 2:
					surface.set_uv(Vector2(t,edge))
					surface.set_uv2(Vector2(kind,0))
					surface.add_vertex(Vector3(float(edge)-.5,0,-t))
			for i in steps:
				var a:=base+i*2
				for n in [a,a+1,a+2,a+1,a+3,a+2]: surface.add_index(n)
			base+=(steps+1)*2
		ribbon=surface.commit()
	mesh=ribbon
	material.shader=SHADER
	material.set_shader_parameter("effect_atlas",ATLAS)
	material.set_shader_parameter("plasma",PLASMA)
	material.set_shader_parameter("electric",electric)
	material.set_shader_parameter("tint",tint)
	material_override=material
	top_level=true
	cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF
	hide()
	set_process(false)

func fire(origin: Vector3, direction: Vector3, distance: float) -> void:
	if distance<=.01 or direction.is_zero_approx(): return
	var up:=Vector3.RIGHT if absf(direction.y)>.99 else Vector3.UP
	global_transform=Transform3D(Basis.looking_at(direction,up),origin)
	# Shader extrusion happens in view space, so include the entire shot for CPU culling.
	custom_aabb=AABB(Vector3(-2,-2,-distance-2),Vector3(4,4,distance+4))
	elapsed=0.0
	lifetime=.106 if electric else clampf(distance/1050.0,.030,.091)+.052
	phase=fmod(phase+2.39996,TAU)
	material.set_shader_parameter("reach",distance)
	material.set_shader_parameter("phase",phase)
	material.set_shader_parameter("age",0.0)
	show()
	set_process(true)

func _process(delta: float) -> void:
	elapsed+=delta
	if elapsed>=lifetime:
		hide()
		set_process(false)
	else:
		material.set_shader_parameter("age",elapsed/lifetime)
