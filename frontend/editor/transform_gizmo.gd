extends Node3D
## Axis geometry and its projected hit regions use the same points.
const AXES := [Vector3.RIGHT,Vector3.UP,Vector3.BACK]
const COLORS := [Color("#ff655e"),Color("#67e88b"),Color("#63a8ff")]
var paths: Array = []
var rotate := false
var shape := MeshInstance3D.new()

func _ready() -> void:
	add_child(shape)
	rebuild(false)

func rebuild(rotation_tool: bool) -> void:
	rotate=rotation_tool
	paths.clear()
	var mesh:=ImmediateMesh.new()
	var mat:=StandardMaterial3D.new()
	mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo=true
	mat.no_depth_test=true
	mat.render_priority=125
	mesh.surface_begin(Mesh.PRIMITIVE_LINES,mat)
	for i in 3:
		var axis: Vector3=AXES[i]
		var side: Vector3=AXES[(i+1)%3]
		var line:=PackedVector3Array()
		if rotate:
			for j in 65: line.append(side.rotated(axis,j*TAU/64.0)*0.8)
		else: line=PackedVector3Array([Vector3.ZERO,axis])
		paths.append(line)
		mesh.surface_set_color(COLORS[i])
		for j in range(1,line.size()):
			mesh.surface_add_vertex(line[j-1])
			mesh.surface_add_vertex(line[j])
		if not rotate:
			for j in 8:
				mesh.surface_add_vertex(axis)
				mesh.surface_add_vertex(axis*0.78+side.rotated(axis,j*TAU/8.0)*0.07)
	mesh.surface_end()
	shape.mesh=mesh
	shape.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func hit(mouse: Vector2, project: Callable) -> int:
	if not visible: return -1
	var found:=-1
	var nearest:=8.0
	for i in paths.size():
		var line: PackedVector3Array=paths[i]
		for j in range(1,line.size()):
			var a: Vector2=project.call(to_global(line[j-1]))
			var b: Vector2=project.call(to_global(line[j]))
			if a.distance_squared_to(b)<0.01: continue
			var distance:=mouse.distance_to(Geometry2D.get_closest_point_to_segment(mouse,a,b))
			if distance<nearest:
				found=i
				nearest=distance
	return found
