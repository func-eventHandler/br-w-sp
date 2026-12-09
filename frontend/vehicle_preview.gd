extends Node3D

## The shops share the playable world's lighting and scenery. Each location has
## its own authored camera. The safe house has a labelled bay for every car.
var hub
var kind := ""
var marker := ""
var camera := Camera3D.new()
var parked := {}
var target_pose := Transform3D.IDENTITY
var target_fov := 40.0
var camera_set := false
var display_body: Node3D
var display_bounds := AABB()
var bay_pose := Transform3D.IDENTITY
var photo_mode := false
var photo_angle := 0.0
var photo_direction := 0.0
var camera_line := Vector3.ZERO
var camera_distance := 6.0
var hidden_marker: Node3D
var arena := preload("res://race/combat_arena.gd").new()

func begin(world_scene, shop_kind: String, marker_id: String) -> void:
	hub = world_scene
	process_mode = Node.PROCESS_MODE_ALWAYS
	kind = shop_kind
	marker = marker_id
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(camera)
	add_child(arena)
	for item in hub.locations.places:
		if item.id == marker:
			hidden_marker = item.node
			hidden_marker.hide()
			break
	hub.car.hide()
	if kind != "SafeHouse":
		park(hub.vehicle_id(), Campaign.setup_for(hub.vehicle_id()), marker)
	select(hub.vehicle_id())

func bay(id: String) -> String:
	return "CarPosition%s%d" % [Campaign.state.world,maxi(1,Campaign.state.cars.find(id)+1)]

func park(id: String, kit: Dictionary, anchor: String) -> void:
	if not hub.world.markers.has(anchor+"_Marker"):
		return
	if parked.has(id):
		var previous: Node3D = parked[id]
		remove_child(previous)
		previous.queue_free()
	var car := Node3D.new()
	add_child(car)
	car.transform = hub.world.markers[anchor+"_Marker"][0]
	var visual := preload("res://vehicles/vehicle_visual.gd").new()
	visual.name = "Visual"
	car.add_child(visual)
	var spec := preload("res://vehicles/vehicle_catalog.gd").resolve(id)
	visual.assemble(spec,int(kit.skin))
	if kit.has("reflectance"): visual.set_reflectance(float(kit.reflectance))
	if visual.horse_animation:
		visual.horse_animation.play("HorseIdle")
		visual.horse_animation.advance(0.0)
	arena.register_vehicle(car,id,kit)
	parked[id] = car

func select(id: String) -> void:
	var anchor := "CarPosition%s1" % Campaign.state.world if kind == "SafeHouse" else marker
	if kind=="SafeHouse":
		if not parked.has(id):
			for previous in parked.values():
				previous.hide()
				previous.queue_free()
			parked.clear()
			park(id,Campaign.setup_for(id),anchor)
	if hub.world.markers.has(anchor+"_Camera"):
		target_pose = hub.world.markers[anchor+"_Camera"][0]
		camera.near = 0.08
		camera.far = 2000
		if kind=="SafeHouse" and parked.has(id):
			display_body=parked[id]
			bay_pose=hub.world.markers[anchor+"_Marker"][0].orthonormalized()
			frame_garage_car()
		else:
			target_fov = 60 if kind in ["DailyChallenge","SpecialMission"] else {"BigTruck":85,"MonsterTruck":65,"Autobot":65,"Tank":80}.get(id,40)
		if not camera_set or kind != "SafeHouse":
			camera.transform = target_pose
			camera.fov = target_fov
		camera_set = true
		camera.make_current()

func frame_garage_car() -> void:
	var rig:Node3D=display_body.get_node("Visual").rig
	var local:=display_body.global_transform.affine_inverse()
	var first:=true
	for mesh:MeshInstance3D in rig.find_children("*","MeshInstance3D",true,false):
		if not mesh.is_visible_in_tree() or not mesh.mesh: continue
		var shape:=mesh.get_aabb()
		# A skinned mesh's authoring bounds can be far above its posed hooves.
		if mesh.skin and mesh.get_node_or_null(mesh.skeleton) is Skeleton3D:
			var skeleton:=mesh.get_node(mesh.skeleton) as Skeleton3D
			skeleton.force_update_all_bone_transforms()
			var posed:=mesh.bake_mesh_from_current_skeleton_pose()
			if posed: shape=posed.get_aabb()
		var box:AABB=local*mesh.global_transform*shape
		display_bounds=box if first else display_bounds.merge(box)
		first=false
	if first: display_bounds=AABB(Vector3(-1,0,-2),Vector3(2,1.4,4))
	# Keep the preview in the actual garage bay, including tall or very long rigs.
	# Its authored camera supplies the horizontal sightline independently of vehicle height.
	var bay_line:Vector3=target_pose.origin-bay_pose.origin
	var flat:=bay_line.slide(Vector3.UP).normalized()
	camera_line=(flat+Vector3.UP*0.32).normalized()
	var radius:=Vector2(display_bounds.size.x,display_bounds.size.z).length()*0.5
	
	var aspect:=maxf(0.5,camera.get_viewport().get_visible_rect().size.aspect())
	var h:=display_bounds.size.y*0.5
	var r:=radius
	var half_view:=tan(deg_to_rad(20.0))
	camera_distance=maxf(4.2,maxf((h+0.31*r)/half_view,(r/aspect)/half_view)+r*0.9)
	photo_angle=0.0
	set_garage_pose()
	choose_clear_sightline(flat)
	set_garage_pose()

func choose_clear_sightline(preferred:Vector3) -> void:
	var space:=get_world_3d().direct_space_state
	var focus:=bay_pose.origin+Vector3.UP*display_bounds.size.y*.48
	var best:=-INF
	var points:Array[Vector3]=[focus]
	for fraction in [.18,.82]:
		for side in [.18,.82]:
			points.append(display_body.to_global(display_bounds.position+display_bounds.size*Vector3(side,.5,fraction)))
	for angle in [0,30,-30,65,-65,110,-110,150,-150,180]:
		for lift in [.29,.08,.51]:
			var line:Vector3=(preferred.rotated(Vector3.UP,deg_to_rad(angle))+Vector3.UP*lift).normalized()
			var sight:=focus+line*camera_distance
			var score:float=0
			for point in points:
				var ray:=PhysicsRayQueryParameters3D.create(point,sight,1<<17)
				if space.intersect_ray(ray).is_empty(): score+=1
			score-=absf(angle)*.0008+absf(lift-.29)*.1
			if score>best:
				best=score
				camera_line=line
			if score>=float(points.size()): return

func set_garage_pose() -> void:
	var turn:=bay_pose.basis*Basis(Vector3.UP,photo_angle)
	var center:=display_bounds.get_center()
	var bottom:=Vector3(center.x,display_bounds.position.y,center.z)
	display_body.transform=Transform3D(turn,bay_pose.origin-turn*bottom)
	var focus:=bay_pose.origin+Vector3.UP*(display_bounds.size.y*0.5)
	target_pose=Transform3D(Basis.looking_at(-camera_line),focus+camera_line*camera_distance)
	target_fov=36.0 if photo_mode else 40.0

func set_photo(on: bool) -> void:
	photo_mode=on
	photo_direction=0
	if not on: photo_angle=0
	if is_instance_valid(display_body): set_garage_pose()

func _process(delta: float) -> void:
	if photo_mode and is_instance_valid(display_body):
		var rate:=photo_direction*0.95 if photo_direction!=0.0 else 0.18
		photo_angle=wrapf(photo_angle+rate*delta,-PI,PI)
		set_garage_pose()
	if not camera_set:
		return
	# MimicSoft in SharedData uses IntSpeed 25 percent per Director frame.
	var weight := 1.0 - pow(0.75, delta * 32.0)
	camera.transform = camera.transform.interpolate_with(target_pose,weight)
	camera.fov = lerpf(camera.fov,target_fov,weight)

func display(id: String, setup: Dictionary) -> void:
	var anchor := bay(id) if kind == "SafeHouse" else marker
	park(id,setup,anchor)
	select(id)

func _exit_tree() -> void:
	if is_instance_valid(hub) and is_instance_valid(hub.car):
		hub.car.show()
		hub.car.chase_camera.make_current()
