extends Node3D
## A private showroom world keeps the transaction preview independent of the live car.
const Catalog := preload("res://vehicles/vehicle_catalog.gd")
const Layout := preload("res://race/mount_layout.gd")
var display_car := Node3D.new()
var visual := preload("res://vehicles/vehicle_visual.gd").new()
var arena := preload("res://race/combat_arena.gd").new()
var camera := Camera3D.new()
var sockets := {}
var model := ""
var heading := -0.5
var centre := Vector3.ZERO
var distance := 6.0

func open(id: String, skin: int) -> void:
	model=id
	var environment := Environment.new()
	environment.background_mode=Environment.BG_COLOR
	environment.background_color=Color("#18212a")
	environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color=Color("#dce8f1")
	environment.ambient_light_energy=0.78
	get_world_3d().environment=environment
	add_child(arena)
	add_child(display_car)
	visual.name="Visual"
	display_car.add_child(visual)
	visual.assemble(Catalog.resolve(id),skin)
	for socket in Layout.SOCKETS:
		var dummy := Layout.dummy(visual.rig,socket,id.begins_with("BR5_"))
		if dummy: sockets[socket]=dummy
	var hull: MeshInstance3D=visual.proxy
	if hull:
		var bounds := display_car.global_transform.affine_inverse()*hull.global_transform*hull.get_aabb()
		centre=bounds.get_center()
		distance=maxf(5.5,bounds.size.length()*1.28)
	var slab := material("#545c60")
	var metal := material("#384750")
	var stripe := material("#c8af5c")
	var lamp := material("#d4efff",true)
	var floor_material := ShaderMaterial.new()
	floor_material.shader = preload("res://frontend/garage/bay_floor.gdshader")
	floor_material.set_shader_parameter("street_atlas",preload("res://worlds/textures/CityStreet_Texture.png"))
	box(Vector3(0,-0.13,0),Vector3(44,0.22,44),floor_material)
	for side in [-1,1]:
		box(Vector3(side*4.8,0.003,0),Vector3(0.10,0.01,12),stripe)
		box(Vector3(side*8,3,7),Vector3(0.5,6.0,0.7),metal)
		box(Vector3(side*3.2,5.7,1),Vector3(0.18,0.10,6.5),lamp)
	box(Vector3(0,3.8,8.0),Vector3(44,7.6,0.3),slab)
	var fixtures := StandardMaterial3D.new()
	fixtures.albedo_texture=preload("res://worlds/textures/WorldMisc_Texture.png")
	fixture(preload("res://worlds/geometry/CitySafeHouseDoor_Object.glb"),Vector3(0,0,7.54),Vector3(0.30,0.58,1),fixtures)
	for n in 2:
		fixture(preload("res://worlds/geometry/OilDrumExplosive_Object.glb"),Vector3(4.6+n*1.35,0,5.1),Vector3.ONE,fixtures)
	for side in [-1,1]:
		box(Vector3(side*6.4,0.7,6.6),Vector3(2.0,1.4,0.8),material("#773c34"))
		for drawer in 3: box(Vector3(side*6.4,0.35+0.38*drawer,6.15),Vector3(1.7,0.04,0.1),metal)
	var key := DirectionalLight3D.new()
	add_child(key)
	key.rotation_degrees=Vector3(-52,28,-10)
	key.light_energy=1.3
	add_child(camera)
	camera.fov=43
	camera.current=true
	rotate_car(0)

func rotate_car(dx: float) -> void:
	heading+=dx*0.012
	display_car.rotation.y=heading
	camera.position=centre+Vector3(0.0,0.43,-1.0).normalized()*distance
	camera.look_at(centre+Vector3.UP*0.12)

func fit(layout: Dictionary) -> void:
	var kit := {}
	Layout.store(kit,layout)
	arena.register_vehicle(display_car,model,kit)

func material(code: String, glow := false) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color=Color(code)
	if glow: mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	return mat

func fixture(scene: PackedScene, at: Vector3, dimensions: Vector3, mat: Material) -> void:
	var node := scene.instantiate() as Node3D
	add_child(node)
	node.position=at
	node.scale=dimensions
	var meshes:=node.find_children("*","MeshInstance3D",true,false)
	if node is MeshInstance3D: meshes.append(node)
	for mesh in meshes: mesh.material_override=mat

func box(at: Vector3, dimensions: Vector3, mat: Material) -> void:
	var node := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size=dimensions
	node.mesh=mesh
	node.material_override=mat
	node.position=at
	add_child(node)
