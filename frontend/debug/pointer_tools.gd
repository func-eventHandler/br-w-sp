extends RefCounted
var tool
var mode := ""
var prop_id := ""
var selected: Node3D
var dragging := false
var held_camera: Camera3D
var camera_was_running := false
var was_locked := false
var drag_height := 0.0

func tool_mode(value: String) -> void:
	release_drag()
	mode = value
	tool.status.text = value+" · click in the world" if value != "" else ""

func hit(point: Vector2, terrain_only: bool) -> Dictionary:
	var camera: Camera3D = tool.get_viewport().get_camera_3d()
	if not camera: return {}
	var start := camera.project_ray_origin(point)
	var ray := PhysicsRayQueryParameters3D.create(start,start+camera.project_ray_normal(point)*5000.0)
	ray.collide_with_areas = not terrain_only
	ray.collision_mask = (1 << 17) if terrain_only else 0xffffffff
	ray.exclude = [tool.car.get_rid()]
	return camera.get_world_3d().direct_space_state.intersect_ray(ray)

func click(point: Vector2) -> void:
	var data := hit(point,mode != "Select prop")
	if data.is_empty():
		tool.status.text = "No surface under the pointer."
		return
	match mode:
		"Teleport vehicle":
			teleport(data.position+Vector3.UP*0.3)
			tool_mode("")
		"Drag vehicle":
			held_camera = tool.get_viewport().get_camera_3d()
			camera_was_running = held_camera.is_processing()
			held_camera.set_process(false)
			was_locked = tool.car.grid_locked
			tool.car.set_grid_locked(true)
			drag_height = 0.45
			dragging = true
			drag(point)
		"Place prop":
			spawn(prop_id,Transform3D(Basis.IDENTITY,data.position+Vector3.UP*0.05))
		"Select prop":
			var node: Node = data.collider
			while node and not node.has_meta("object_id"):
				if node.has_meta("prop"): node = node.get_meta("prop")
				else: node = node.get_parent()
			if node:
				selected = node
				tool.status.text = str(node.get_meta("object_id"))
				tool.refresh()
			else: tool.status.text = "Choose a placed prop."

func drag(point: Vector2) -> void:
	if not dragging: return
	var data := hit(point,true)
	if not data.is_empty():
		tool.car.global_position = data.position+Vector3.UP*drag_height
		tool.car.reset_physics_interpolation()

func release_drag() -> void:
	if not dragging: return
	dragging = false
	if is_instance_valid(held_camera): held_camera.set_process(camera_was_running)
	if is_instance_valid(tool.car): tool.car.set_grid_locked(was_locked)

func teleport(point: Vector3) -> void:
	var actor = tool.car
	var pose: Transform3D = actor.global_transform
	pose.origin = point
	actor.respawn_at(pose)
	if tool.hub: tool.game.locations.suppress_arrival(point)

func spawn(id: String, pose: Transform3D) -> void:
	if id.is_empty(): return
	var world = tool.game.world
	var previous: int = world.get_child_count()
	world._add_prop(id,pose)
	if world.get_child_count() == previous: return
	selected = world.get_child(-1)
	var key: String = selected.get_meta("object_id")
	tool.game.arena.register_props({key:[selected]})
	tool.status.text = "Placed "+id.trim_suffix("_Object")
	tool.refresh()

func remove_selected() -> void:
	if not is_instance_valid(selected): return
	var id: String = selected.get_meta("object_id")
	tool.game.world.props.get(id,[]).erase(selected)
	tool.game.arena.props.erase(selected)
	selected.queue_free()
	selected = null
	tool.refresh()
