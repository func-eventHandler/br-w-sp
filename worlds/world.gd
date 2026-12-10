extends Node3D

## Pass a layout ID such as StreetLife1, a DailyChallenge ID, or WorldCityDay.
## build() also works outside the tree. All coordinates use metres and -Z forward.
@export var preview_layout := ""
@export var draw_distance := 1000.0
@export var play_ambience := true
@export var movable_props := true
## A title flyover draws the level but never drives or shoots in it.
@export var build_collisions := true
## Gameplay override requested for the port. Settings.ini originally used MountedGuns=0.
@export var mounted_guns_enabled := true
@export var sam_sites_enabled := true

const SURFACE := preload("res://worlds/surface.gdshader")
const EXTERIOR := preload("res://worlds/exterior.gdshader")
# Welded triangle edges and winding were checked per disconnected shell in these solid props.
# Open surfaces (including foliage, ramps and tunnel interiors) use the two-sided shader.
const CLOSED_PROPS := {
	"AmmoCrateExplosive_Object":true, "Barrel_Object":true, "CarTyre_Object":true,
	"ContainerRed_Object":true, "ContainerYellow2_Object":true, "ContainerYellow_Object":true,
	"HayStack_Object":true, "LogBig_Object":true, "LogSmall_Object":true,
	"OilDrumExplosive_Object":true, "OilDrumNormal_Object":true, "Pallet_Object":true,
	"ParkingMeter_Object":true, "Pylon_Object":true, "RoadBlockArrows_Object":true,
	"Rock1_Object":true, "Rock2_Object":true, "Rock3_Object":true, "Rock4_Object":true,
	"SandBag_Object":true, "SeaContainerRed1_Object":true, "SeaContainerRed2_Object":true,
	"SeaOilDrum_Object":true, "SeaOilDrumExplosive_Object":true, "StopSign_Object":true,
	"StorageCrate_Object":true, "VendingMachine_Object":true,
}
const SKY_SURFACE := preload("res://worlds/sky_surface.gdshader")
const ROAM_TERRAIN := preload("res://worlds/roam_terrain.gdshader")
## The skyline follows the driving camera. Overhead optics render only the map below it.
const SKY_RENDER_LAYER := 20
const GEOMETRY := "res://worlds/geometry/%s.glb"
const LAYOUT := "res://worlds/layouts/%s.json"
const HELPERS := ["StartLine_Object", "FinishLine_Object", "CheckPoint_Object", "Checkpoint_Object"]
var route := PackedVector3Array()
var markers := {}
var props := {}
var traffic_routes := {}
var layout_id := ""
var night := false
var orbital_weather := 0.0
var _orbital_light := 0.0
var _sky: Node3D
var environment_settings := {}
var environment_root: WorldEnvironment
var sunlight: DirectionalLight3D
var _horizon := Color.WHITE
var _materials := {}
var _libraries := {}
var _shapes := {}
var _prop_data := {}
var _prop_contact := PhysicsMaterial.new()
## Merged free-roam world (WorldRoam): the region whose sky, fog and ambience are active.
var region := ""
var _settings := {}
var _ambient: AudioStreamPlayer
var _fade: Tween

func _init() -> void:
	_prop_contact.friction = 0.5
	_prop_contact.bounce = 0.2

func _ready() -> void:
	Campaign.settings_changed.connect(_quality_changed)
	if not preview_layout.is_empty() and layout_id.is_empty():
		build(preview_layout)

static func layout_path(id: String) -> String:
	# Director's event table differs from the two SuperOffRoad cast filenames.
	return LAYOUT % id.replace("SuperOffroad","SuperOffRoad")

func build(id: String, custom_layout: Dictionary = {}, custom_settings: Dictionary = {}, frame_tree: SceneTree = null) -> void:
	for child in get_children():
		child.free()
	_sky = null
	markers.clear()
	props.clear()
	traffic_routes.clear()
	route.clear()
	_materials.clear()
	_libraries.clear()
	_shapes.clear()
	var definitions := _json("res://worlds/environment.json")
	var settings: Dictionary = definitions.get(id, definitions.get(id + "Day", {}))
	settings = settings.merged(custom_settings,true)
	_settings = settings
	region = ""
	layout_id = id if not custom_layout.is_empty() else str(settings.get("reference", ""))
	if layout_id.is_empty():
		layout_id = id
	if custom_layout.is_empty() and not FileAccess.file_exists(layout_path(layout_id)):
		layout_id = str(settings.get("region", id.trim_suffix("Day").trim_suffix("Night")))
	if custom_layout.is_empty() and not FileAccess.file_exists(layout_path(layout_id)):
		push_error("Missing world layout %s for %s" % [layout_id, id])
		return
	var data := _json(layout_path(layout_id)) if custom_layout.is_empty() else custom_layout
	night = bool(custom_settings.get("night",id.ends_with("Night")))
	_prop_data = _json("res://worlds/props.json")
	# In a single-threaded browser a long build also stalls the server's socket service.
	var slice_started:=Time.get_ticks_msec()
	var tile_warps: Dictionary={}
	for tile_index in data.tiles.size():
		var tile: Array=data.tiles[tile_index]
		if frame_tree and Time.get_ticks_msec()-slice_started>=8:
			await frame_tree.process_frame
			slice_started=Time.get_ticks_msec()
		if frame_tree: Online.load_mark("Road tiles")
		var edits: Dictionary=tile[5].get("modification",{}) if tile.size()>5 else {}
		var instance := _instance(tile[0]) if edits.is_empty() else preload("res://worlds/tile_edit/geometry.gd").build(tile[0],edits)
		if not edits.is_empty():
			var warp:=preload("res://worlds/tile_edit/deformation.gd").new()
			warp.configure(tile[0],edits)
			if warp.active: tile_warps[tile_index]=warp
		if instance == null:
			continue
		instance.position = _vector(tile[1])
		if tile.size()>4:
			var q: Array = tile[4]
			instance.quaternion = Quaternion(q[0],q[1],q[2],q[3]).normalized()
		elif tile.size()>3:
			instance.rotation.y = deg_to_rad(float(tile[3]))
		_prepare(instance, build_collisions and not bool(tile[2]))
		add_child(instance)
	for i in data.route.size():
		var owner:=int(data.route_tiles[i]) if data.has("route_tiles") else -1
		var point:=_vector(data.route[i])
		if tile_warps.has(owner): point=warped_point(data.tiles[owner],tile_warps[owner],point)
		route.append(point)
	for road in data.get("traffic", {}):
		var traffic := PackedVector3Array()
		for point in data.traffic[road]:
			traffic.append(_vector(point))
		traffic_routes[road] = traffic
	if frame_tree: Online.load_mark("World props")
	for key in data.markers:
		markers[key] = []
		for entry in data.markers[key]:
			if frame_tree and Time.get_ticks_msec()-slice_started>=8:
				await frame_tree.process_frame
				slice_started=Time.get_ticks_msec()
			var orientation := Quaternion(entry[3],entry[4],entry[5],entry[6]).normalized()
			var pose := Transform3D(Basis(orientation), _vector(entry))
			if not tile_warps.is_empty():
				var closest:=-1
				var distance:=INF
				for i in data.tiles.size():
					var d:=pose.origin.distance_squared_to(_vector(data.tiles[i][1]))
					if d<distance and not data.tiles[i][2]: closest=i;distance=d
				if tile_warps.has(closest): pose.origin=warped_point(data.tiles[closest],tile_warps[closest],pose.origin)
			markers[key].append(pose)
			if key.ends_with("_Object") and not key in HELPERS and not key.ends_with("Start_Object"):
				_add_prop(key, pose,entry[7] if entry.size()>7 else {})
	if frame_tree: Online.load_mark("Sky and lighting")
	_environment(settings)
	var bloom := preload("res://worlds/bloom.gd").new()
	add_child(bloom)
	bloom.configure(str(custom_settings.get("bloom",id)))
	if layout_id.begins_with("World") and play_ambience:
		_ambient = AudioStreamPlayer.new()
		_ambient.volume_db = -13
		add_child(_ambient)
		_ambient.finished.connect(_ambient.play)
		if layout_id != "WorldRoam":
			_ambient.stream = _ambience(layout_id.trim_prefix("World"))
			if is_inside_tree():
				_ambient.play()
			else:
				_ambient.autoplay = true
	if layout_id == "WorldRoam":
		set_region(str(settings.get("start_region", "City")), true)

static func warped_point(tile: Array,warp,point: Vector3) -> Vector3:
	var t:=Transform3D.IDENTITY
	t.origin=Vector3(tile[1][0],tile[1][1],tile[1][2])
	if tile.size()>4:
		var q:Array=tile[4]
		t.basis=Basis(Quaternion(q[0],q[1],q[2],q[3]).normalized())
	elif tile.size()>3: t.basis=Basis(Vector3.UP,deg_to_rad(tile[3]))
	return point+t.basis*warp.offset(t.affine_inverse()*point)

func spawn_transform() -> Transform3D:
	for key in ["Player1Start_Object", "SafeHouse%s_Marker" % layout_id.trim_prefix("World")]:
		if markers.has(key):
			return markers[key][0]
	if route.size() >= 2:
		return Transform3D(Basis.looking_at(route[1] - route[0]), route[0])
	return Transform3D.IDENTITY

func _instance(key: String) -> Node3D:
	if not _libraries.has(key):
		_libraries[key] = load(GEOMETRY % key) if ResourceLoader.exists(GEOMETRY % key) else null
	var scene: PackedScene = _libraries[key]
	return scene.instantiate() as Node3D if scene else null

func _json(path: String) -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}

func _vector(values: Array) -> Vector3:
	return Vector3(values[0], values[1], values[2])

func _mesh_nodes(root: Node3D) -> Array[Node]:
	var meshes := root.find_children("*", "MeshInstance3D", true, false)
	if root is MeshInstance3D:
		meshes.append(root)
	return meshes

func _prepare(root: Node3D, collide: bool, sky := false) -> void:
	var asset_id := root.scene_file_path.get_file().get_basename()
	var closed_prop := not sky and CLOSED_PROPS.has(asset_id)
	for child in _mesh_nodes(root):
		var mi := child as MeshInstance3D
		var mesh_name := str(mi.mesh.resource_name)
		var invisible := "InvisibleWall" in mesh_name or mesh_name.ends_with("Collision")
		mi.visible = not invisible
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if sky:
			mi.layers = 1 << (SKY_RENDER_LAYER - 1)
		else:
			mi.visibility_range_end = draw_distance
		for i in mi.mesh.get_surface_count():
			var original := mi.mesh.surface_get_material(i)
			if original:
				var binding := original.resource_name
				# Only SkyboxOpaque disables blending in the Director shader setup.
				# The sea strip and full skyline atlas both have a feathered alpha channel.
				if sky and not mesh_name.ends_with("Opaque") and not "Gradient" in binding:
					binding = binding.replace("~solid", "~alpha")
				var exterior := closed_prop and (mesh_name == asset_id or mesh_name == asset_id+"_"+asset_id) and binding.ends_with("~solid")
				mi.set_surface_override_material(i, _material(binding, sky, exterior))
		if collide and not "Transparent" in mesh_name and not "Waves" in mesh_name:
			var body := StaticBody3D.new()
			# Only fixed world geometry receives vehicle shadows. The regular
			# physics layer still carries collisions with props and vehicle rigs.
			if not invisible:
				body.set_collision_layer_value(18,true)
			if mi.has_meta("road_grip"): body.set_meta("road_grip",mi.get_meta("road_grip"))
			mi.add_child(body)
			_shape(body, mi.mesh, false)

func _shape(body: CollisionObject3D, mesh: Mesh, convex: bool, factor:=Vector3.ONE) -> void:
	var key := "%s/%s/%s" % [mesh.get_instance_id(), convex, factor]
	if not _shapes.has(key):
		var shape: Shape3D
		if convex:
			shape = mesh.create_convex_shape(true, false)
		else:
			var trimesh := mesh.create_trimesh_shape()
			if trimesh:
				trimesh.backface_collision = true
			shape = trimesh
		if factor!=Vector3.ONE and shape:
			if shape is ConvexPolygonShape3D:
				var points:PackedVector3Array=shape.points
				for i in points.size(): points[i]*=factor
				shape.points=points
			elif shape is ConcavePolygonShape3D:
				var faces:PackedVector3Array=shape.get_faces()
				for i in faces.size(): faces[i]*=factor
				shape.set_faces(faces)
		_shapes[key] = shape
	if _shapes[key]:
		var collider := CollisionShape3D.new()
		collider.shape = _shapes[key]
		body.add_child(collider)

func _add_prop(key: String, pose: Transform3D, overrides := {}, authored := true) -> Node3D:
	var model := _instance(key)
	if not model:
		return null
	# Lingo symbol comparisons ignore case. The mesh and placement are named
	# LandmarkCity, while damage rules and saved progress use LandMarkCity.
	if key.begins_with("Landmark"):
		key = key.replace("Landmark","LandMark")
	var definition: Dictionary = _prop_data.get(key, {}).merged(overrides,true)
	var mass_value := float(definition.get("mass", 0.0))
	var body: Node3D
	if not build_collisions or key == "FinishText_Object":
		body = Node3D.new()
	elif movable_props and mass_value > 0.0 and not definition.get("pinned", false):
		var dynamic := RigidBody3D.new()
		dynamic.mass = mass_value
		dynamic.gravity_scale = 39.24 / float(ProjectSettings.get_setting("physics/3d/default_gravity"))
		dynamic.physics_material_override = _prop_contact
		dynamic.sleeping = true
		body = dynamic
	else:
		body = StaticBody3D.new()
	body.name = key
	body.transform = pose
	body.set_meta("object_id", key)
	if not overrides.is_empty(): body.set_meta("prop_options",overrides)
	var factor:=_vector(overrides.get("scale",[1,1,1]))
	model.scale*=factor
	body.add_child(model)
	_prepare(model, false)
	if body is CollisionObject3D:
		for mi in _mesh_nodes(model):
			_shape(body, mi.mesh, body is RigidBody3D,factor)
	add_child(body)
	if authored:
		if not props.has(key): props[key] = []
		props[key].append(body)
	return body

func replace_landmark(id: String) -> void:
	var asset := id.replace("LandMark","Landmark")
	var destroyed := asset.replace("_Object","Destroyed_Object")
	var canonical := asset.replace("Landmark","LandMark")
	if not markers.has(asset) or props.has(destroyed.replace("Landmark","LandMark")):
		return
	for node in props.get(canonical,[]):
		if is_instance_valid(node):
			node.hide()
			node.queue_free()
	props.erase(canonical)
	for pose in markers[asset]:
		_add_prop(destroyed,pose)

func _texture(stem: String) -> Texture2D:
	if stem == "none" or stem == "":
		return null
	if night and stem in ["WorldSeaDay_Texture", "WorldWavesDay_Texture"]:
		stem = stem.replace("Day", "Night")
	return load("res://worlds/textures/%s.png" % stem) as Texture2D

func _quality_changed() -> void:
	if not night: return
	for material in _materials.values():
		if material is ShaderMaterial and material.shader in [SURFACE, EXTERIOR]:
			material.set_shader_parameter("high_effects",Campaign.state.settings.get("effects","medium") == "high")

func _material(id: String, sky: bool, exterior := false) -> Material:
	var cache_key := "%s/%s/%s" % [id,sky,exterior]
	if _materials.has(cache_key):
		return _materials[cache_key]
	var parts := id.split("~")
	if parts.size() != 3:
		push_warning("Unknown world material binding %s" % id)
		return null
	if parts[0] == "RoamTerrain":
		var ground := ShaderMaterial.new()
		ground.shader = ROAM_TERRAIN
		ground.set_shader_parameter("atlas", _texture("WorldStreet_Texture"))
		ground.set_shader_parameter("night", night)
		_materials[cache_key] = ground
		return ground
	var diffuse := _texture(parts[0])
	var material: Material
	if sky:
		var backdrop := ShaderMaterial.new()
		backdrop.shader = SKY_SURFACE
		backdrop.set_shader_parameter("atlas", diffuse)
		backdrop.set_shader_parameter("horizon", _horizon)
		backdrop.set_shader_parameter("opaque", parts[2] != "alpha")
		# These meshes share a baked pivot. Giving the dome its own order keeps the
		# skyline and clouds in front when the transparency sorter sees equal origins.
		backdrop.render_priority = -120 if "Gradient" in parts[0] or parts[2] == "solid" else -119
		material = backdrop
	elif parts[2] == "alpha" and ("Transparent" in parts[0] or "Waves" in parts[0]):
		# The projection under the Jungle rig reads alpha 112/255 at its centre.
		# Alpha testing turns this and the tunnel shadows into solid charcoal.
		var overlay := ShaderMaterial.new()
		overlay.shader = preload("res://worlds/transparent_surface.gdshader")
		overlay.set_shader_parameter("diffuse",diffuse)
		overlay.set_shader_parameter("night",float(night))
		material = overlay
	else:
		var surface := ShaderMaterial.new()
		surface.shader = EXTERIOR if exterior else SURFACE
		surface.set_shader_parameter("diffuse", diffuse)
		var lightmap := _texture(parts[1])
		surface.set_shader_parameter("has_baked_light", lightmap != null)
		surface.set_shader_parameter("baked_light", lightmap)
		surface.set_shader_parameter("cutout", parts[2] == "alpha")
		surface.set_shader_parameter("night", float(night))
		surface.set_shader_parameter("high_effects",Campaign.state.settings.get("effects","medium") == "high")
		if parts[0] == "WorldMisc_Texture":
			surface.set_shader_parameter("night_emission", _texture("WorldMiscAdditive_Texture"))
		elif parts[0] == "WorldBuildings_Texture" and (layout_id == "WorldCity" or parts[1].begins_with("WorldCity")):
			surface.set_shader_parameter("night_emission", _texture("WorldBuildingsAdditive_Texture"))
		if parts[0] == "Arrows_Texture":
			surface.set_shader_parameter("stepped_arrows", true)
		if parts[0] == "Finish_Texture":
			surface.set_shader_parameter("scroll_rate", -0.01 / 0.03)
		material = surface
	_materials[cache_key] = material
	return material

var clock_active := false
var clock_sky: Node3D
var clock_materials := []
var phase_last := -10.0
var clock_colors: Array[Color] = []

func blend_clock(phase: float) -> void:
	if absf(phase-phase_last)<0.0003: return
	phase_last = phase
	if not clock_active:
		set_online_night(false)
		clock_active = true
		var settings := _json("res://worlds/environment.json")
		clock_colors.clear()
		for suffix in ["Day","Night"]:
			var rgb: Array = settings.get(layout_id+suffix,{}).get("color",[58,67,91])
			clock_colors.append(Color8(rgb[0],rgb[1],rgb[2]))
		var sky_id := str(settings.get(layout_id+"Night",{}).get("sky",layout_id.replace("World","Skybox")))
		if sky_id.is_empty(): sky_id=layout_id.replace("World","Skybox")
		clock_sky = _instance("SkyboxesNight_"+sky_id)
		if clock_sky:
			add_child(clock_sky)
			clock_sky.scale=Vector3.ONE*4.98
			_prepare(clock_sky,false,true)
			preload("res://worlds/cloud_drift.gd").new().configure(clock_sky,self,_mesh_nodes(clock_sky))
			var copies := {}
			for mesh in _mesh_nodes(clock_sky):
				for i in mesh.mesh.get_surface_count():
					var mat = mesh.get_active_material(i)
					if not mat is ShaderMaterial: continue
					if not copies.has(mat):
						copies[mat]=mat.duplicate()
						copies[mat].render_priority=mat.render_priority+2
						clock_materials.append(copies[mat])
					mesh.set_surface_override_material(i,copies[mat])
	var weight := smoothstep(-0.45,0.45,-cos(TAU*phase))
	var color := clock_colors[0].lerp(clock_colors[1],weight)
	environment_root.environment.fog_light_color=color
	environment_root.environment.background_color=color
	environment_root.environment.ambient_light_energy=lerpf(0.85,0.45,weight)
	sunlight.rotation_degrees=Vector3(-49*cos(TAU*phase),-28+360*phase,0)
	sunlight.light_energy=lerpf(0.85,0.3,weight)
	for mat in clock_materials:
		mat.set_shader_parameter("opacity",weight)
		mat.set_shader_parameter("horizon",color)
	for mat in _materials.values():
		if mat.shader in [SURFACE,EXTERIOR,preload("res://worlds/transparent_surface.gdshader")]: mat.set_shader_parameter("night",weight)

func set_online_night(value: bool) -> void:
	if clock_active:
		clock_active=false
		phase_last=-10.0
		if is_instance_valid(clock_sky): clock_sky.queue_free()
		clock_materials.clear()
		night=not value
	if night==value or not is_instance_valid(environment_root): return
	night = value
	for key: String in _materials.keys():
		var mat = _materials[key]
		if mat.shader == SKY_SURFACE:
			_materials.erase(key)
			continue
		mat.set_shader_parameter("night",float(night))
		var diffuse := key.get_slice("~",0)
		if diffuse in ["WorldWavesDay_Texture","WorldSeaDay_Texture"]: mat.set_shader_parameter("diffuse",_texture(diffuse))
		if night and mat.shader in [SURFACE, EXTERIOR]:
			if diffuse=="WorldMisc_Texture": mat.set_shader_parameter("night_emission",_texture("WorldMiscAdditive_Texture"))
			elif diffuse=="WorldBuildings_Texture" and (layout_id=="WorldCity" or key.get_slice("~",1).begins_with("WorldCity")): mat.set_shader_parameter("night_emission",_texture("WorldBuildingsAdditive_Texture"))
	for node in [environment_root,sunlight,_sky]:
		if is_instance_valid(node):
			remove_child(node)
			node.queue_free()
	var definitions := _json("res://worlds/environment.json")
	_environment(definitions.get(layout_id+("Night" if night else "Day"),environment_settings))
	_quality_changed()

## Original road and building materials contain baked lighting and ignore OmniLight3D.
func light_orbital_impact(point: Vector3, energy: float, color := Color.WHITE) -> void:
	if energy <= 0.0 and _orbital_light <= 0.0: return
	_orbital_light = energy
	for mat: Material in _materials.values():
		if mat is ShaderMaterial and mat.shader in [SURFACE, EXTERIOR]:
			mat.set_shader_parameter("orbital_origin",point)
			mat.set_shader_parameter("orbital_color",color)
			mat.set_shader_parameter("orbital_energy",energy)

func set_reactor_blackout(fraction: float) -> void:
	for mat in _materials.values():
		if mat is ShaderMaterial and mat.shader==SKY_SURFACE: mat.set_shader_parameter("reactor_blackout",fraction)

func _environment(settings: Dictionary) -> void:
	if environment_settings.is_empty(): environment_settings = settings.duplicate()
	var rgb: Array = settings.get("color", [108,146,180])
	var color := Color8(int(rgb[0]), int(rgb[1]), int(rgb[2]))
	_horizon = color
	var fog: Array = settings.get("fog", [100,800])
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = color
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 0.85 if not night else 0.45
	env.fog_enabled = true
	env.fog_light_color = color
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = fog[0]
	env.fog_depth_end = fog[1]
	env.fog_density = 1.0
	if ResourceLoader.exists("res://nfs_ramp.png"):
		env.adjustment_enabled = true
		env.adjustment_color_correction = load("res://nfs_ramp.png")
	var surroundings := WorldEnvironment.new()
	environment_root = surroundings
	surroundings.environment = env
	add_child(surroundings)
	var sun := DirectionalLight3D.new()
	sunlight = sun
	sun.rotation_degrees = Vector3(-49, -28, 0)
	sun.light_energy = 0.85 if not night else 0.3
	add_child(sun)
	if layout_id != "WorldRoam":
		_build_sky(str(settings.get("sky", "")), layout_id)
	elif not region.is_empty():
		# set_online_night rebuilds the environment; keep the active region's sky.
		var current := region
		region = ""
		set_region(current, true)

func _build_sky(sky_name: String, world_id: String) -> void:
	if is_instance_valid(_sky):
		_sky.queue_free()
		_sky = null
	if sky_name.is_empty():
		sky_name = world_id.replace("World", "Skybox")
		if sky_name == "SkyboxIndustrial" and not night:
			sky_name = "SkyboxCity"
	_sky = _instance("Skyboxes%s_%s" % ["Night" if night else "Day", sky_name])
	if _sky:
		_sky.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		_prepare(_sky,false,true)
		preload("res://worlds/cloud_drift.gd").new().configure(_sky,self,_mesh_nodes(_sky))
		if world_id == "WorldIndustrial" and not night:
			for part in _mesh_nodes(_sky):
				if part.mesh.resource_name in ["SkyboxCityMountains", "SkyboxCityOilRig", "SkyboxCitySkyline"]:
					part.hide()
		_sky.scale = Vector3.ONE * 5.0
		add_child(_sky)

## Merged roam only: crossfade fog/background, swap the sky and the ambience loop.
func set_region(id: String, instant := false) -> void:
	if id == region or not is_instance_valid(environment_root):
		return
	region = id
	var env := environment_root.environment
	var definitions := _json("res://worlds/environment.json")
	var settings: Dictionary = definitions.get("World%s%s" % [id, "Night" if night else "Day"], _settings)
	var rgb: Array = settings.get("color", [108,146,180])
	var color := Color8(int(rgb[0]), int(rgb[1]), int(rgb[2]))
	var fog: Array = settings.get("fog", [100,800])
	if _fade and _fade.is_valid():
		_fade.kill()
	_build_sky(str(settings.get("sky", "")), "World" + id)
	if instant or not is_inside_tree():
		_apply_horizon(color)
		env.fog_depth_begin = fog[0]
		env.fog_depth_end = fog[1]
	else:
		_fade = create_tween().set_parallel()
		_fade.tween_method(_apply_horizon, env.background_color, color, 2.5)
		_fade.tween_property(env, "fog_depth_begin", float(fog[0]), 2.5)
		_fade.tween_property(env, "fog_depth_end", float(fog[1]), 2.5)
	if _ambient:
		_ambient.stream = _ambience(id)
		if _ambient.stream and is_inside_tree():
			_ambient.play()

## Ambience loops may be Ogg Vorbis or WAV depending on the build; accept either.
func _ambience(id: String) -> AudioStream:
	for extension in ["ogg", "wav"]:
		var path := "res://worlds/ambience/%s.%s" % [id, extension]
		if ResourceLoader.exists(path):
			return load(path)
	return null

func _apply_horizon(color: Color) -> void:
	_horizon = color
	var env := environment_root.environment
	env.background_color = color
	env.fog_light_color = color
	for material in _materials.values():
		if material is ShaderMaterial and material.shader == SKY_SURFACE:
			material.set_shader_parameter("horizon", color)

func _process(_delta: float) -> void:
	if is_instance_valid(_sky):
		var camera := get_viewport().get_camera_3d()
		if camera:
			# Director keeps sky X/Y centred but copies the player camera's positive altitude.
			# Our five-times enlarged backdrop needs the same scaled vertical parallax.
			_sky.global_position = camera.global_position - Vector3.UP * maxf(0.0, camera.global_position.y) * _sky.scale.y
			if clock_active and is_instance_valid(clock_sky): clock_sky.position = _sky.position
			if camera.far < 10000:
				camera.far = 10000
