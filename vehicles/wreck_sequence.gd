extends Node3D

## The decompiled ImpactTime event uses a wall-clock timeout of 5 seconds.
## The vehicle respawn event fires at 5.5 seconds, independently of time scale.
var driver
var focus: RigidBody3D
var recover: Callable
var camera := Camera3D.new()
var fade := ColorRect.new()
var screen := CanvasLayer.new()
var elapsed := 0.0
var old_scale := 1.0
var owned_scale := false
var heading := 0.0
var revived := false
var collision_layer_before := 0

static func start(parent: Node3D, car, arena, on_recover: Callable) -> Node3D:
	var seq = load("res://vehicles/wreck_sequence.gd").new()
	seq.name = "WreckSequence"
	seq.driver = car
	seq.recover = on_recover
	seq.focus = preload("res://worlds/wreckage.gd").spawn(parent,car.global_position,"car",car,arena.rigs.get(car,[]))
	var photo = parent.get_node_or_null("/root/PhotoMode")
	seq.old_scale = photo.prior_scale if photo and is_instance_valid(photo.camera) else Engine.time_scale
	car.set_meta("wreck_active",true)
	seq.heading = car.global_rotation.y
	seq.collision_layer_before = car.collision_layer
	arena.set_gun_sound(car,"",false)
	arena.play_at("ExplosionLarge_SFX",car.global_position,-4)
	arena.particles.burst(car.global_position,8.0,0.65,seq.focus)
	car.release_mouse()
	car.hide()
	car.set_deferred("collision_layer",0)
	car.set_physics_process(false)
	parent.add_child(seq)
	return seq

func _ready() -> void:
	add_child(camera)
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	camera.global_transform = driver.chase_camera.global_transform
	camera.fov = 65.0
	camera.far = 500.0
	var photo = get_node_or_null("/root/PhotoMode")
	if not driver.menu_protected and (not photo or not is_instance_valid(photo.camera)):
		camera.make_current()
	screen.visible=not driver.menu_protected
	screen.layer = 48
	add_child(screen)
	screen.add_child(fade)
	fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade.color = Color(0,0,0,0)

func _process(delta: float) -> void:
	var photo = get_node_or_null("/root/PhotoMode")
	if photo and is_instance_valid(photo.camera):
		return
	if not revived and not camera.current and not driver.menu_protected:
		camera.make_current()
	var real_step := delta / maxf(0.0001,Engine.time_scale)
	elapsed += real_step
	var online = get_node_or_null("/root/Online")
	if (not online or not online.enabled) and elapsed < 5.0 and Campaign.cheat("wreck_slowmo",true):
		owned_scale = true
		Engine.time_scale = move_toward(Engine.time_scale, old_scale * 0.1, 0.2 * 32.0 * real_step)
	elif owned_scale:
		restore_clock()
	if not revived:
		var at: Vector3 = driver.global_position
		if is_instance_valid(focus) and focus.is_inside_tree():
			at = focus.get_global_transform_interpolated().origin
		# ExplodingCar uses a 10.5 m trailing offset, 2.55 m lift and 65° FOV.
		# Video 3 circles from the rear quarter to a side view during the burst.
		var yaw := heading + lerpf(0.35,2.35,clampf(elapsed / 4.8,0,1))
		var goal := at + Vector3(0,2.55,10.5).rotated(Vector3.UP,yaw)
		camera.global_position = camera.global_position.lerp(goal,1.0 - pow(0.35,32.0*real_step))
		if camera.global_position.distance_squared_to(at) > 0.01:
			camera.look_at(at)
		fade.color.a = smoothstep(5.17,5.466,elapsed)
		if elapsed >= 5.5:
			revived = true
			driver.remove_meta("wreck_active")
			driver.show()
			driver.collision_layer = collision_layer_before
			driver.set_physics_process(true)
			recover.call()
			if not driver.menu_protected: driver.chase_camera.make_current()
			if is_instance_valid(focus):
				focus.get_parent().queue_free()
	else:
		fade.color.a = 1.0 - smoothstep(5.5,5.82,elapsed)
		if elapsed >= 5.82:
			queue_free()

func restore_clock() -> void:
	if not owned_scale:
		return
	var photo = get_node_or_null("/root/PhotoMode")
	if photo and is_instance_valid(photo.camera):
		photo.prior_scale = old_scale
	else:
		Engine.time_scale = old_scale
	owned_scale = false

func _exit_tree() -> void:
	restore_clock()
	if is_instance_valid(driver) and driver.has_meta("wreck_active"):
		driver.remove_meta("wreck_active")
	if is_instance_valid(driver) and is_instance_valid(driver.chase_camera) and driver.chase_camera.is_inside_tree() and camera.current and not driver.menu_protected:
		driver.chase_camera.make_current()
