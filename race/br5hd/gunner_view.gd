extends Node3D
const CapturedPointer := preload("res://vehicles/captured_pointer.gd")
var vehicle
var sight: Camera3D
var previous: Camera3D
var hud
var yaw_node: Node3D
var pitch_node: Node3D
var yaw_rest: Basis
var pitch_rest: Basis
var yaw := 0.0
var pitch := 0.0
var yaw_limit := PI
var look_delta := Vector2.ZERO
var cancel_requested := false
var previous_mouse := Input.MOUSE_MODE_VISIBLE
var doors: Dictionary={}
var opening := 0.0
var remote_timer := 0.0

func configure(car, swivel: Node3D, elevation: Node3D, rear: bool, traverse: float) -> void:
	vehicle=car
	yaw_node=swivel
	pitch_node=elevation
	yaw_rest=swivel.basis
	pitch_rest=elevation.basis
	yaw_limit=deg_to_rad(traverse)
	if rear:
		for door_name in ["ArmoredTruckDoorLeft","ArmoredTruckDoorRight","UndertakerRearDoorLeft","UndertakerRearDoorRight"]:
			var door=car.find_child(door_name,true,false)
			if door: doors[door]=door.basis
	set_process_input(false)
	set_physics_process(false)

func start(title: String) -> void:
	cancel_requested=false
	if sight or vehicle.has_meta("br5_gunner"): return
	vehicle.set_meta("br5_gunner",self)
	previous=get_viewport().get_camera_3d()
	sight=Camera3D.new()
	pitch_node.add_child(sight)
	sight.position=Vector3(0,0.42,0.55)
	sight.near=0.07
	sight.fov=65
	sight.make_current()
	previous_mouse=Input.mouse_mode
	if vehicle.chase_camera: vehicle.chase_camera.release_aim_pointer(true)
	Input.mouse_mode=Input.MOUSE_MODE_CAPTURED
	hud=preload("res://race/br5hd/special_sight.gd").new()
	hud.open(self,vehicle,title.trim_suffix(" (BR5)"))
	set_process_input(true)

func _input(event: InputEvent) -> void:
	if not sight or not sight.current or not vehicle.accepts_player_input(): return
	if event.is_action_pressed("pause"):
		cancel_requested=true
		stop()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and Input.mouse_mode==Input.MOUSE_MODE_CAPTURED:
		look_delta+=CapturedPointer.movement(event,get_viewport(),true)

func operate(remaining: float) -> void:
	if not sight: return
	if not vehicle.accepts_player_input() or not sight.current or vehicle.health<=0:
		cancel_requested=true
		stop()
		return
	yaw=wrapf(yaw-deg_to_rad(look_delta.x*0.5),-PI,PI)
	pitch=clampf(pitch-deg_to_rad(look_delta.y*0.5),deg_to_rad(-30),deg_to_rad(20))
	look_delta=Vector2.ZERO
	yaw=clampf(yaw,-yaw_limit,yaw_limit)
	pose(yaw,pitch)
	hud.countdown(remaining)

func pose(horizontal: float, vertical: float) -> void:
	yaw_node.basis=yaw_rest*Basis(Vector3.UP,horizontal)
	if pitch_node==yaw_node: yaw_node.basis*=Basis(Vector3.RIGHT,vertical)
	else: pitch_node.basis=pitch_rest*Basis(Vector3.RIGHT,vertical)

func aim_at_point(point: Vector3, fraction: float) -> void:
	var local: Vector3=(yaw_node.get_parent_node_3d().global_basis*yaw_rest).inverse()*(point-yaw_node.global_position).normalized()
	var goal:=clampf(atan2(-local.x,-local.z),-yaw_limit,yaw_limit)
	yaw=lerp_angle(yaw,goal,fraction)
	pitch=lerpf(pitch,clampf(asin(clampf(local.y,-1,1)),deg_to_rad(-30),deg_to_rad(20)),fraction)
	pose(yaw,pitch)

func remote_shot() -> void:
	remote_timer=1.0
	set_physics_process(true)

func _physics_process(delta: float) -> void:
	remote_timer=maxf(0,remote_timer-delta)
	hatch(remote_timer>0,delta)
	if remote_timer==0 and opening==0:
		pose(0,0)
		set_physics_process(false)

func hatch(active: bool, delta: float) -> void:
	var next:=move_toward(opening,1.0 if active else 0.0,delta/0.3)
	if opening==next: return
	opening=next
	for door in doors:
		if is_instance_valid(door):
			door.basis=doors[door]*Basis(Vector3.UP,deg_to_rad(-120 if str(door.name).ends_with("Left") else 120)*opening)

func stop() -> void:
	if is_instance_valid(sight):
		if sight.current and is_instance_valid(previous) and previous.is_inside_tree(): previous.make_current()
		sight.queue_free()
		sight=null
		if Input.mouse_mode==Input.MOUSE_MODE_CAPTURED: Input.mouse_mode=previous_mouse
	if is_instance_valid(hud): hud.close()
	hud=null
	if is_instance_valid(vehicle) and vehicle.has_meta("br5_gunner") and vehicle.get_meta("br5_gunner")==self: vehicle.remove_meta("br5_gunner")
	set_process_input(false)
	yaw=0
	pitch=0
	look_delta=Vector2.ZERO
	if is_instance_valid(yaw_node) and is_instance_valid(pitch_node): pose(0,0)

func _exit_tree() -> void:
	stop()
	hatch(false,1)
