extends MeshInstance3D

## Director repeats RocketTrail along the path and uses RocketTrail2 once over
## the entire ribbon to taper its color and opacity toward the oldest section.
const SURFACE := preload("res://race/rocket_trail.gdshader")
var points := PackedVector3Array()
var ribbon := ImmediateMesh.new()
var width := 0.3
var clock := 0.0
var material := ShaderMaterial.new()

func _ready() -> void:
	mesh = ribbon
	material.shader = SURFACE
	material.set_shader_parameter("opacity",1.0)
	material.set_shader_parameter("ribbon",preload("res://worlds/textures/RocketTrail_Texture.png"))
	material.set_shader_parameter("falloff",preload("res://race/art/RocketTrail2.png"))
	material_override = material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func advance(at: Vector3, delta: float) -> void:
	clock += delta
	if points.is_empty() or clock >= 1.0/32.0:
		points.append(at)
		clock = 0
		if points.size() > 130:
			points.remove_at(0)
	if points.size() < 2:
		return
	var cam := get_viewport().get_camera_3d()
	if not cam:
		return
	ribbon.clear_surfaces()
	ribbon.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in points.size():
		var pos := points[i]
		var dir := (points[mini(i+1,points.size()-1)] - points[maxi(0,i-1)]).normalized()
		var side := dir.cross(pos.direction_to(cam.global_position)).normalized()*width
		var age := 1.0 - float(i)/(points.size()-1)
		for edge in 2:
			ribbon.surface_set_uv(Vector2(edge,float(i)))
			ribbon.surface_set_uv2(Vector2(edge,age))
			ribbon.surface_add_vertex(to_local(pos+side*(1 if edge else -1)))
	ribbon.surface_end()

func fade() -> void:
	var tween := create_tween()
	tween.tween_property(material,"shader_parameter/opacity",0.0,20.0/32.0)
	tween.tween_callback(queue_free)
