extends Control

## Interface.fbx uses meshes as sprites. Director swaps a model's resource while
## retaining its transformation, including negative scale and rotated UV panels.
const PAINT := preload("res://frontend/art/SprayShopSkins_Texture.png")
const OVERLAYS := preload("res://frontend/art/InterfaceOverlays_Texture.png")
const ATLAS := preload("res://race/art/Interface.png")
static var parts: Dictionary = {}
static var meshes := {}
static var transforms := {}
var shapes: Array[Dictionary] = []

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if parts.is_empty():
		parts = JSON.parse_string(FileAccess.get_file_as_string("res://race/data/interface.json"))

func put(key: String, resource := "", color := Color.WHITE) -> void:
	if parts.has(key):
		shapes.append({"key":key,"resource":key if resource.is_empty() else resource,"color":color})
		queue_redraw()

func placement(key: String) -> Transform2D:
	if transforms.has(key):
		return transforms[key]
	var part: Dictionary = parts[key]
	var basis: Array = part.basis
	transforms[key] = Transform2D(Vector2(basis[0],basis[1]),Vector2(basis[2],basis[3]),Vector2(part.xy[0],part.xy[1]))
	return transforms[key]

func bounds(key: String, resource := "") -> Rect2:
	var verts: Array = parts[key if resource.is_empty() else resource].v
	var pose := placement(key)
	var rect := Rect2(pose * Vector2(verts[0],verts[1]),Vector2.ZERO)
	for i in range(2,verts.size(),2):
		rect = rect.expand(pose * Vector2(verts[i],verts[i+1]))
	return rect

# A clock digit can change every simulation tick. Send its existing triangle
# mesh to CanvasItem instead of triangulating each glyph again on every draw.
func sprite_mesh(id: String) -> ArrayMesh:
	if meshes.has(id):
		return meshes[id]
	var data: Dictionary = parts[id]
	var verts := PackedVector2Array()
	var uvs := PackedVector2Array()
	for i in range(0,data.v.size(),2):
		verts.append(Vector2(data.v[i],data.v[i+1]))
		uvs.append(Vector2(data.uv[i],data.uv[i+1]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	meshes[id] = mesh
	return mesh

func _draw() -> void:
	for item in shapes:
		if item.resource in ["InterfaceOrbitalStrikeCannon","InterfaceGunship","InterfaceBomber"]:
			var box := bounds(item.key)
			draw_string(preload("res://frontend/fonts/Bebas.ttf"),box.position + Vector2(0,box.size.y-2),
				("ORBITAL STRIKE CANNON" if item.resource == "InterfaceOrbitalStrikeCannon" else str(item.resource).trim_prefix("Interface").to_upper()),HORIZONTAL_ALIGNMENT_LEFT,box.size.x,13,Color.WHITE)
			continue
		if not parts.has(item.resource):
			continue
		var source: String = parts[item.resource].material
		var texture := ATLAS
		if "SprayShopSkins" in source:
			texture = PAINT
		elif "InterfaceOverlays" in source:
			texture = OVERLAYS
		draw_mesh(sprite_mesh(item.resource),texture,placement(item.key),item.color)
