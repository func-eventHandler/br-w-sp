extends CanvasLayer

signal confirmed(points: PackedVector3Array)
signal dismissed
const BEGIN := preload("res://race/orbital/OrbitalBegin_SFX.ogg")
const LOOP := preload("res://race/orbital/OrbitalLoop_SFX.ogg")
const CONFIRM := preload("res://race/orbital/OrbitalConfirm_SFX.ogg")
const CapturedPointer := preload("res://vehicles/captured_pointer.gd")
const MAX_POINTS := 96
const FEED_SIZE := Vector2(201, 125.25)
const BASE_FOV := 11.0
const MIN_ZOOM := 0.45
const MAX_ZOOM := 4.0
const ZOOM_PER_NOTCH := 1.25
const TrackWorld := preload("res://worlds/world.gd")
var arena
var car
var view := SubViewport.new()
var eye := Camera3D.new()
var panel := Control.new()
var hud := preload("res://race/orbital/feed_overlay.gd").new()
var crt := ShaderMaterial.new()
var loop_voice := AudioStreamPlayer.new()
var focus := Vector3.ZERO
var base := Vector3.ZERO
var aim_offset := Vector2.ZERO
var sample_needed := false
var pending_stroke_start := false
var stroke_start := Vector2.ZERO
var ground_probe := PhysicsRayQueryParameters3D.new()
var idle_render_time := 0.0
var closing := false
var zoom := 1.0
var requested_zoom := 1.0
var path := PackedVector3Array()
var distance := 0.0
var budget := 130.0
var feed_name := "Orbital"
var reach := 250.0
var drawing := false
var wait_release := false
var close_requested := false
var committing := false
var opening := 0.0
var finished := false
var browser_document: JavaScriptObject
var lock_callback: JavaScriptObject
var browser_captured := false

func begin(owner_arena, driver, spec: Dictionary, at: Vector3) -> void:
	arena=owner_arena
	car=driver
	base=driver.global_position
	focus=at
	ground_probe.collision_mask = 1 << 17
	reach=spec.range
	aim_offset=Vector2(at.x-base.x, at.z-base.z).limit_length(reach)
	sample_needed = true
	budget=spec.get("path_length",130.0)
	feed_name=spec.get("designation","Orbital")
	layer=10
	driver.set_meta("orbital_targeting",true)
	driver.release_mouse(true)
	if OS.has_feature("web"):
		browser_document = JavaScriptBridge.get_interface("document")
		if browser_document:
			browser_captured = browser_document.pointerLockElement != null
			lock_callback = JavaScriptBridge.create_callback(_browser_lock_changed)
			browser_document.addEventListener("pointerlockchange", lock_callback)
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	wait_release=Input.is_action_pressed("br5_special")
	view.size=Vector2i(480,300)
	view.world_3d=driver.get_world_3d()
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	view.handle_input_locally=false
	view.audio_listener_enable_3d=false
	add_child(view)
	view.add_child(eye)
	# Track fog is tuned for a driver's eye. At satellite altitude it obscures the entire road.
	var surroundings: Environment = view.world_3d.environment
	eye.environment = surroundings.duplicate() if surroundings else Environment.new()
	eye.environment.fog_enabled = false
	eye.set_cull_mask_value(TrackWorld.SKY_RENDER_LAYER, false)
	eye.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	eye.fov=BASE_FOV
	eye.near=0.5
	eye.far=2000
	eye.current=true
	eye.basis=Basis.looking_at(Vector3.DOWN,Vector3.FORWARD)
	eye.global_position = Vector3(at.x, base.y + 520.0, at.z)
	add_child(panel)
	panel.mouse_filter=Control.MOUSE_FILTER_IGNORE
	panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	panel.offset_right = -8
	panel.offset_top = 7
	panel.offset_left = panel.offset_right - FEED_SIZE.x
	panel.offset_bottom = panel.offset_top + FEED_SIZE.y
	panel.clip_contents = true
	get_viewport().size_changed.connect(resize_feed)
	resize_feed()
	var image:=TextureRect.new()
	image.mouse_filter=Control.MOUSE_FILTER_IGNORE
	image.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	image.texture=view.get_texture()
	crt.shader=preload("res://race/orbital/crt.gdshader")
	var tint := Color(0.52,0.80,1.0)
	if feed_name == "Gunship": tint = Color(1.0,0.44,0.39)
	elif feed_name == "Bomber": tint = Color(0.53,1.0,0.58)
	hud.caption_color = tint.lightened(0.34)
	crt.set_shader_parameter("phosphor_tint",Vector3(tint.r,tint.g,tint.b))
	image.material=crt
	panel.add_child(image)
	image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.add_child(hud)
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.feed=self
	hud.mouse_filter=Control.MOUSE_FILTER_IGNORE
	play_local(BEGIN)
	loop_voice.bus=&"Effects"
	loop_voice.stream=LOOP
	loop_voice.volume_db=-12
	add_child(loop_voice)
	loop_voice.play()

func play_local(clip: AudioStream) -> void:
	var voice:=AudioStreamPlayer.new()
	voice.bus=&"Effects"
	voice.stream=clip
	voice.volume_db=-6
	arena.add_child(voice)
	voice.finished.connect(voice.queue_free)
	voice.play()

func resize_feed() -> void:
	var display_size := FEED_SIZE * panel.get_viewport_transform().get_scale()
	view.size = Vector2i(Vector2(480, 300) * clampf(display_size.x / 480.0, 0.25, 1.0))
	view.render_target_update_mode = SubViewport.UPDATE_ONCE

func _process(delta: float) -> void:
	if finished or closing: return
	# Stay at satellite altitude as the reticle crosses roofs, bridges and lower ground.
	var next_eye := Vector3(base.x + aim_offset.x, base.y + 520.0, base.z + aim_offset.y)
	var panning := eye.global_position != next_eye
	var zooming := not is_equal_approx(zoom, requested_zoom)
	if panning: eye.global_position = next_eye
	if zooming:
		zoom = lerpf(zoom, requested_zoom, 1.0 - exp(-18.0 * delta))
		eye.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(BASE_FOV) * 0.5) / zoom))
	idle_render_time += delta
	# The main camera stays at display rate. An idle CRT only needs 30 fresh pictures per second.
	if panning or zooming or idle_render_time >= 1.0 / 30.0:
		idle_render_time = 0.0
		view.render_target_update_mode = SubViewport.UPDATE_ONCE
		hud.queue_redraw()

func _input(event: InputEvent) -> void:
	if finished: return
	if event is InputEventKey and event.pressed and event.keycode==KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		begin_close(false)
	elif event is InputEventMouseMotion:
		get_viewport().set_input_as_handled()
		if closing: return
		var motion := CapturedPointer.movement(event, get_viewport())
		if motion.is_zero_approx(): return
		if wait_release and opening >= 0.95 and Input.is_action_pressed("br5_special"):
			start_stroke()
			wait_release = false
		aim_offset = (aim_offset + motion * (0.26 / zoom)).limit_length(reach)
		sample_needed = true
	elif event.is_action("br5_special") or event is InputEventMouseButton:
		if not event.is_action("br5_special") and event.button_index not in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]: return
		if event is InputEventKey and event.echo: return
		get_viewport().set_input_as_handled()
		if closing: return
		if event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			if event.pressed:
				# Touchpads may report a fraction of a notch. Some wheel backends report zero.
				var steps: float = event.factor if event.factor > 0.0 else 1.0
				var direction := 1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
				requested_zoom = clampf(requested_zoom * pow(ZOOM_PER_NOTCH, direction * steps), MIN_ZOOM, MAX_ZOOM)
			return
		if event.pressed:
			if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			if opening < 0.95:
				wait_release = true
			elif not wait_release:
				start_stroke()
		else:
			wait_release=false
			if drawing: close_requested=true

func start_stroke() -> void:
	drawing = true
	stroke_start = Vector2(base.x, base.z) + aim_offset
	pending_stroke_start = true
	path.clear()
	distance = 0.0

func _physics_process(delta: float) -> void:
	if finished: return
	if not is_instance_valid(car) or car.health<=0 or not car.is_visible_in_tree() or car.menu_protected or car.get_meta("input_suspended",false):
		cancel()
		return
	opening=move_toward(opening,0.0 if closing else 1.0,delta*(5.0 if closing else 4.5))
	crt.set_shader_parameter("opening",opening)
	hud.visible=opening>0.88
	if closing:
		if opening == 0.0:
			if committing:
				play_local(CONFIRM)
				finished = true
				release_pointer()
				confirmed.emit(path)
				queue_free()
			else: cancel()
		return
	# Pan with the driver while framing. Once the pen is down its ink stays on the terrain.
	var previous_center := Vector2(base.x,base.z)
	base = car.global_position
	var new_center := Vector2(base.x,base.z)
	if new_center != previous_center:
		if drawing:
			var relative := aim_offset + previous_center - new_center
			aim_offset = relative.limit_length(reach)
			if relative.length() > reach:
				close_requested = true
				sample_needed = false
		else:
			sample_needed = true
	if pending_stroke_start:
		pending_stroke_start = false
		focus = ground_at(stroke_start)
		path.append(focus)
		sample_needed = stroke_start != new_center + aim_offset
	if sample_needed:
		sample_needed = false
		focus = ground_at(new_center + aim_offset)
	if drawing and not path.is_empty():
		var last := path[-1]
		var step := last.distance_to(focus)
		if step >= maxf(1.0, budget/75.0) or close_requested:
			step = minf(step, budget - distance)
			if step > 0.01:
				path.append(last.move_toward(focus, step))
				distance += step
			if distance >= budget-0.01 or path.size() >= MAX_POINTS: close_requested = true
	if close_requested:
		close_requested=false
		drawing=false
		if path.size()>=2 and distance>=1:
			begin_close(true)
		else: path.clear()

func ground_at(world_xz: Vector2) -> Vector3:
	var at := Vector3(world_xz.x, base.y, world_xz.y)
	ground_probe.from = at + Vector3.UP * 600.0
	ground_probe.to = at + Vector3.DOWN * 1000.0
	var hit: Dictionary = car.get_world_3d().direct_space_state.intersect_ray(ground_probe)
	return hit.get("position", at)

func _browser_lock_changed(_args: Array) -> void:
	# Browsers can consume Escape themselves before Godot receives the key event.
	var captured := browser_document.pointerLockElement != null
	if browser_captured and not captured and not finished and not closing:
		begin_close(false)
	browser_captured = captured

func begin_close(confirm: bool) -> void:
	closing = true
	committing = confirm
	drawing = false
	loop_voice.stop()
	# Hold the last video frame as the CRT collapses to a line.
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED

func release_pointer() -> void:
	if is_instance_valid(car):
		car.remove_meta("orbital_targeting")
		if car.is_inside_tree() and is_instance_valid(car.chase_camera) and car.chase_camera.is_inside_tree() and car.chase_camera.tracks_primary():
			car.chase_camera.sync_aim_pointer(false)
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE

func cancel() -> void:
	if finished: return
	finished=true
	loop_voice.stop()
	release_pointer()
	dismissed.emit()
	queue_free()

func _exit_tree() -> void:
	if browser_document and lock_callback:
		browser_document.removeEventListener("pointerlockchange", lock_callback)
		lock_callback = null
		browser_document = null
	if not finished:
		finished = true
		release_pointer()
