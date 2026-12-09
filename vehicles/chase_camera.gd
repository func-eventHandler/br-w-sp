extends Camera3D

const CapturedPointer := preload("res://vehicles/captured_pointer.gd")
var target: Node3D
var pivot := Vector3.ZERO
var heading := 0.0
var offset := Vector3(0, 1.55, 5.5)
var pitch := -8.0
var chassis_height := 0.7
var position_rate := 33.594
var rotation_rate := 4.456
var base_fov := 55.0
var scope_weight:=0.0
var boost_fov := 75.0
var orbit_yaw := 0.0
var primary_port: Node3D
var aim_bearing := Vector2.ZERO
var following_primary := false
var owns_pointer := false
var snapped := false
var preset := "Default"
var factory_offset := Vector3.ZERO
var factory_pitch := -8.0
var glass
var glass_layer: CanvasLayer
var glass_enabled:=false
var glass_eye:=Vector3(0,0.8,-1.0)
var hidden_layers: Dictionary={}
var mounted_count: int=-1
const COCKPIT_LAYER:=16

func set_preset(value: String) -> void:
	preset = value
	offset = factory_offset
	pitch = factory_pitch
	match value:
		"Hood":
			offset = Vector3(0,0.45,-0.72)
			pitch = -3.0
		"Far": offset *= 1.85
		"Cinematic":
			offset = Vector3(3.1,2.0,7.5)
			pitch = -7.0
	reset_follow()

func follow(body: Node3D, spec: Dictionary, center_height: float) -> void:
	target = body
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var source: Array = spec.get("camera_offset", [0, -5.5, 1.55])
	offset = Vector3(source[0], source[2], -source[1])
	pitch = float(spec.get("camera_rotation", [82, 0, 0])[0]) - 90.0
	factory_offset = offset
	factory_pitch = pitch
	chassis_height = center_height
	near = 0.15
	far = 1500.0
	fov = 55.0
	current = not body.menu_protected
	reset_follow()

func reset_follow() -> void:
	snapped = false

func tracks_primary() -> bool:
	return current and is_instance_valid(target) and not target.aiming_special() and target.accepts_player_input() and target.health>0 \
		and Campaign.cheat("orbit_camera") \
		and not target.has_meta("turret_yaw") and not target.flight_mouse and not DebugTools.dock and not PhotoMode.camera

func sync_aim_pointer(take_pointer := true) -> void:
	var active := tracks_primary()
	if active==following_primary: return
	if not active:
		release_aim_pointer()
		return
	following_primary=true
	var barrel := -global_basis.z.normalized()
	var nose := -target.global_basis.z
	aim_bearing=Vector2(angle_difference(atan2(-nose.x,-nose.z),atan2(-barrel.x,-barrel.z)),
		asin(clampf(barrel.y,-1.0,1.0)))
	if take_pointer: capture_aim_pointer()

func capture_aim_pointer() -> void:
	Input.mouse_mode=Input.MOUSE_MODE_CAPTURED
	owns_pointer=true

func release_aim_pointer(keep_capture := false) -> void:
	following_primary=false
	if not keep_capture and owns_pointer and Input.mouse_mode==Input.MOUSE_MODE_CAPTURED and not PhotoMode.camera:
		Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	owns_pointer=false

func _input(event: InputEvent) -> void:
	if not following_primary or not owns_pointer or not tracks_primary(): return
	if event is InputEventKey and event.pressed and event.keycode==KEY_ESCAPE:
		Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
		owns_pointer=false
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and Input.mouse_mode==Input.MOUSE_MODE_CAPTURED:
		var movement := CapturedPointer.movement(event, get_viewport(), true)
		aim_bearing.x=wrapf(aim_bearing.x-movement.x*0.005,-PI,PI)
		aim_bearing.y=clampf(aim_bearing.y-movement.y*0.003,-deg_to_rad(55),deg_to_rad(55))

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT \
		and Input.mouse_mode!=Input.MOUSE_MODE_CAPTURED and following_primary and tracks_primary():
		capture_aim_pointer()
		get_viewport().set_input_as_handled()

func _exit_tree() -> void:
	set_glass(false)
	release_aim_pointer()

func set_glass(on: bool) -> void:
	if glass_enabled==on: return
	glass_enabled=on
	set_cull_mask_value(COCKPIT_LAYER,not on)
	if on:
		if not glass_layer:
			glass_layer=CanvasLayer.new()
			glass_layer.layer=4
			add_child(glass_layer)
			glass=preload("res://vehicles/flight_instruments.gd").new()
			glass_layer.add_child(glass)
			glass.camera=self
			glass.car=target
		var shape=target.get_node("Collider")
		var vis=target.get_node("Visual")
		if vis.proxy:
			var bounds:AABB=target.global_transform.affine_inverse()*vis.proxy.global_transform*vis.proxy.get_aabb()
			glass_eye=bounds.get_center()+Vector3(0,bounds.size.y*0.29,-bounds.size.z*0.20)
		else: glass_eye=shape.position+Vector3.UP*0.45
		hide_local_hull()
	else:
		for key in hidden_layers:
			var part=instance_from_id(key) if is_instance_id_valid(key) else null
			if part: part.layers=hidden_layers[key]
		hidden_layers.clear()
		mounted_count=-1
	if glass_layer: glass_layer.visible=on

func hide_local_hull() -> void:
	var visual=target.get_node("Visual")
	mounted_count=visual.get_child_count()
	for part in visual.find_children("*","GeometryInstance3D",true,false):
		var key:int=part.get_instance_id()
		if not hidden_layers.has(key):
			hidden_layers[key]=part.layers
			part.layers=1<<(COCKPIT_LAYER-1)

func _process(delta: float) -> void:
	if not is_instance_valid(target):
		return
	sync_aim_pointer()
	var reverse: bool = target.accepts_player_input() and Input.is_action_pressed("look_back")
	var pose := target.get_global_transform_interpolated()
	var cockpit:bool=current and target.spec.family=="Planes" and Campaign.cheat("flight_cockpit") and target.health>0 and target.visible and not target.menu_protected
	set_glass(cockpit)
	var defense:=target.has_meta("core_defense_driver")
	var scope:bool=defense and target.get_meta("defense_scoped",false) and target.accepts_player_input() and not DebugTools.dock
	scope_weight=lerpf(scope_weight,1 if scope else 0,1-exp(-11*delta))
	var driving_fov:=lerpf(75.5,40.0,scope_weight) if defense else (boost_fov if target.get("boost_seconds")>0 else base_fov)+float(target.get_meta("event_fov",0.0))
	if cockpit:
		if target.get_node("Visual").get_child_count()!=mounted_count: hide_local_hull()
		global_transform=pose.translated_local(glass_eye)
		fov=base_fov
		return
	if Campaign.cheat("chassis_camera") and not tracks_primary():
		var body_basis:=pose.basis.orthonormalized()
		if reverse: body_basis*=Basis(Vector3.UP,PI)
		var dest:=pose.origin+body_basis*(offset+Vector3.UP*chassis_height)
		var orientation:=body_basis*Basis(Vector3.RIGHT,deg_to_rad(pitch)*(1-scope_weight))
		global_position=global_position.lerp(dest,1.0-exp(-position_rate*delta)) if snapped else dest
		global_basis=global_basis.orthonormalized().slerp(orientation,1.0-exp(-rotation_rate*delta)) if snapped else orientation
		fov=lerpf(fov,driving_fov,1-exp(-12*delta))
		snapped=true
		return
	var forward := -pose.basis.z
	var yaw_target := atan2(-forward.x, -forward.z)
	var focus := pose.origin + Vector3.UP * chassis_height
	if not snapped:
		heading = yaw_target
		pivot = focus
		snapped = true
	# Position and rotation follow different fractions at the original 32 fps.
	pivot = pivot.lerp(focus, 1.0 - exp(-position_rate * delta))
	heading = lerp_angle(heading, yaw_target, 1.0 - exp(-rotation_rate * delta))
	if preset == "Hood":
		heading = yaw_target
		pivot = focus
	var yaw := heading + orbit_yaw
	var view_pitch := deg_to_rad(pitch)
	var camera_offset := Vector3(0, 2, 5.5) if reverse else offset
	if not reverse and tracks_primary():
		yaw = yaw_target + aim_bearing.x
		view_pitch = aim_bearing.y
		camera_offset = camera_offset.rotated(Vector3.RIGHT,view_pitch)
		camera_offset.y = maxf(camera_offset.y,0.35)
	if reverse: yaw += PI
	global_position = pivot + camera_offset.rotated(Vector3.UP,yaw)
	global_rotation = Vector3(view_pitch*(1),yaw,0)
	fov = lerpf(fov, driving_fov, 1.0 - pow(0.75, delta * 32.0))
