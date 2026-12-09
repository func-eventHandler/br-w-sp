extends CanvasLayer

## A detached camera. World and race physics can stay paused while this layer
## uses a wall clock to move the camera at a constant real-world speed.
const Controls := preload("res://frontend/photo/controls.gd")
const GAME_ACTIONS := [&"accelerate", &"brake", &"steer_left", &"steer_right", &"handbrake",
	&"look_back", &"fire_primary", &"fire_secondary", &"fire_special", &"reset_vehicle",
	&"pause", &"horn", &"lights", &"strafe_left", &"strafe_right", &"interact", &"map", &"next_music_track", &"nitro", &"flight_shift", &"flight_mouse_toggle", &"ui_accept"]
var camera: Camera3D
var previous: Camera3D
var dock: PanelContainer
var lens: MeshInstance3D
var color_layer: CanvasLayer
var color_material: ShaderMaterial
var bindings := {}
var layers := {}
var bookmark := {}
var prior_pause := false
var prior_scale := 1.0
var prior_cursor := Input.MOUSE_MODE_VISIBLE
var fly_speed := 16.0
var looking := false
var capturing := false
var last_tick := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 95
	set_process(false)

func _input(event: InputEvent) -> void:
	if Online.typing: return
	if event.is_action_pressed("photo_mode", false, true):
		if camera:
			close()
		elif not open():
			return
		get_viewport().set_input_as_handled()
		return
	if not camera:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE: close()
			KEY_SPACE: set_frozen(not get_tree().paused)
			KEY_TAB: dock.visible = not dock.visible
			KEY_F12: capture()
			_: return
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		looking = event.pressed
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if looking else Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseMotion and looking:
		var movement := preload("res://vehicles/captured_pointer.gd").movement(event, get_viewport())
		camera.rotation.y -= movement.x * 0.0025
		camera.rotation.x = clampf(camera.rotation.x - movement.y * 0.0025, -1.55, 1.55)
	elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		set_fov(camera.fov + (-2.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 2.0))
	else:
		return
	get_viewport().set_input_as_handled()

func open() -> bool:
	var target := get_tree().get_first_node_in_group("editor_playtest_viewport") as Viewport
	previous = (target if target else get_viewport()).get_camera_3d()
	if not is_instance_valid(previous) or get_tree().get_first_node_in_group("br4_gameplay") == null:
		previous = null
		return false
	prior_pause = get_tree().paused
	prior_scale = Engine.time_scale
	prior_cursor = Input.mouse_mode
	var pose := previous.global_transform
	camera = Camera3D.new()
	camera.name = "FreeCamera"
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	camera.fov = previous.fov
	camera.near = minf(previous.near,0.1)
	camera.far = previous.far
	camera.cull_mask = previous.cull_mask
	camera.keep_aspect = previous.keep_aspect
	var env := previous.environment if previous.environment else previous.get_world_3d().environment
	camera.environment = env.duplicate() if env else Environment.new()
	previous.get_viewport().add_child(camera)
	camera.global_transform = pose
	camera.make_current()
	previous.tree_exiting.connect(close, CONNECT_ONE_SHOT)
	for action in GAME_ACTIONS:
		bindings[action] = InputMap.action_get_events(action)
		Input.action_release(action)
		InputMap.action_erase_events(action)
	# Only layers that were visible on entry may be shown again. This keeps the
	# underlying race HUD hidden while photographing a shop or results screen.
	for ui: CanvasLayer in get_tree().root.find_children("*", "CanvasLayer", true, false):
		if ui != self and ui.layer > 0:
			layers[ui] = ui.visible
	show_hud(false)
	build_lens()
	if not is_online(): get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	dock = Controls.new()
	add_child(dock)
	dock.build(self)
	bookmark.clear()
	last_tick = Time.get_ticks_usec()
	set_process(true)
	return true

func build_lens() -> void:
	lens = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(2,2)
	lens.mesh = quad
	lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://frontend/photo/focus.gdshader")
	# The captured opaque scene is blurred first. Glass, smoke, and HUD can
	# then draw in their proper order on the Compatibility renderer.
	mat.render_priority = -120
	lens.material_override = mat
	camera.add_child(lens)
	lens.position.z = -1
	lens.extra_cull_margin = 2
	lens.hide()
	color_layer = CanvasLayer.new()
	color_layer.layer = 0
	color_layer.custom_viewport = camera.get_viewport()
	add_child(color_layer)
	var frame_copy := BackBufferCopy.new()
	frame_copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	color_layer.add_child(frame_copy)
	var rect := ColorRect.new()
	color_layer.add_child(rect)
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	color_material = ShaderMaterial.new()
	color_material.shader = preload("res://frontend/photo/color_grade.gdshader")
	rect.material = color_material

func close() -> void:
	if not camera:
		return
	set_process(false)
	show_hud(true)
	layers.clear()
	for action in bindings:
		for event: InputEvent in bindings[action]:
			InputMap.action_add_event(action, event)
	bindings.clear()
	Input.mouse_mode = prior_cursor
	looking = false
	Engine.time_scale = prior_scale
	get_tree().paused = prior_pause
	if is_instance_valid(previous) and previous.is_inside_tree():
		if previous.tree_exiting.is_connected(close):
			previous.tree_exiting.disconnect(close)
		previous.make_current()
	previous = null
	camera.queue_free()
	camera = null
	dock.hide()
	dock.queue_free()
	dock = null
	color_layer.hide()
	color_layer.queue_free()
	color_material = null
	lens = null

func show_hud(on: bool) -> void:
	for ui in layers:
		if is_instance_valid(ui):
			ui.visible = on and layers[ui]

func _process(_scaled_delta: float) -> void:
	var now := Time.get_ticks_usec()
	var dt := minf(float(now - last_tick) / 1000000.0, 0.1)
	last_tick = now
	var lateral := axis(KEY_D, KEY_A)
	var vertical := axis(KEY_E, KEY_Q)
	var forward := axis(KEY_S, KEY_W)
	var motion := camera.basis.x * lateral + Vector3.UP * vertical + camera.basis.z * forward
	var speed := fly_speed * (4.0 if Input.is_physical_key_pressed(KEY_SHIFT) else 1.0)
	camera.position += motion.limit_length(1.0) * speed * dt
	var roll := axis(KEY_X, KEY_Z)
	if roll != 0:
		set_roll(rad_to_deg(camera.rotation.z) + roll * dt * 55.0)

func axis(positive: Key, negative: Key) -> float:
	return float(Input.is_physical_key_pressed(positive)) - float(Input.is_physical_key_pressed(negative))

func set_fov(value: float) -> void:
	camera.fov = clampf(value,12,120)
	dock.sync("Field of view",camera.fov)

func set_roll(degrees: float) -> void:
	camera.rotation.z = deg_to_rad(wrapf(degrees,-180,180))
	dock.sync("Roll",rad_to_deg(camera.rotation.z))

func set_focus_distance(value: float) -> void:
	lens.material_override.set_shader_parameter("focus_distance",value)
	dock.sync("Focus (m)",value)

func set_blur(value: float) -> void:
	lens.material_override.set_shader_parameter("lens_blur",value)
	lens.visible = value > 0.0

func focus_centre() -> void:
	var origin := camera.global_position
	var direction := -camera.global_basis.z
	var ray := PhysicsRayQueryParameters3D.create(origin, origin + direction * 300.0)
	var hit := camera.get_world_3d().direct_space_state.intersect_ray(ray)
	set_focus_distance(clampf(origin.distance_to(hit.position) if not hit.is_empty() else 300.0, 0.5, 300.0))

func grade_value(value: float, parameter: String) -> void:
	color_material.set_shader_parameter(parameter,value)

func set_fog(value: float) -> void:
	camera.environment.fog_enabled = value > 0.0
	camera.environment.fog_density = value

func set_fog_end(value: float) -> void:
	camera.environment.fog_depth_end = value
	camera.environment.fog_depth_begin = minf(camera.environment.fog_depth_begin, value * 0.9)

func set_fog_color(color: Color) -> void:
	camera.environment.fog_light_color = color

func is_online() -> bool:
	var online = get_node_or_null("/root/Online")
	return is_instance_valid(online) and online.enabled

func set_frozen(on: bool) -> void:
	if is_online(): return
	get_tree().paused = on
	dock.freeze_button.set_pressed_no_signal(on)

func set_time_scale(value: float) -> void:
	if is_online(): return
	Engine.time_scale = value

func set_speed(value: float) -> void:
	fly_speed = value

func store_angle() -> void:
	bookmark = {"pose":camera.global_transform, "fov":camera.fov}

func recall_angle() -> void:
	if not bookmark.is_empty():
		camera.global_transform = bookmark.pose
		set_fov(bookmark.fov)
		dock.sync("Roll", rad_to_deg(camera.rotation.z))

func capture() -> void:
	if capturing:
		return
	capturing = true
	var current_dock := dock
	var restore_visibility := current_dock.visible
	current_dock.hide()
	await RenderingServer.frame_post_draw
	var dir := "user://photos"
	var err := DirAccess.make_dir_recursive_absolute(dir)
	var stamp := Time.get_datetime_string_from_system().replace(":","-")
	var path := "%s/BR4-%s-%s.png" % [dir,stamp,Time.get_ticks_usec()]
	if err == OK:
		err = camera.get_viewport().get_texture().get_image().save_png(path)
	if is_instance_valid(current_dock):
		current_dock.visible = restore_visibility
		current_dock.note.text = "Saved to " + ProjectSettings.globalize_path(dir) if err == OK else error_string(err)
		current_dock.note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	capturing = false
