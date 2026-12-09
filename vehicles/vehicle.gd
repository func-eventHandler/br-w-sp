extends CharacterBody3D

signal destroyed
signal damaged(amount: float)
signal presentation_event(kind: String, strength: float)
signal wrecked_in_collision(other)
signal physical_impacted

const Catalog := preload("res://vehicles/vehicle_catalog.gd")
const ChaseCamera := preload("res://vehicles/chase_camera.gd")
const TEMPO := 32.0
## Peak body-local pitch, yaw and roll speeds in radians per second.
const AEROBATIC_RATES := Vector3(1.45, 1.35, 2.9)
const CarDynamics := preload("res://vehicles/car_dynamics.gd")

@export var vehicle_id := "Bullet350"
## Zero selects the preset's original skin.
@export_range(0, 4) var skin := 0
@export var player_controlled := false
@export var driving_enabled := true
## Fixed-wing aircraft fly forward continuously. Track helicopters use the same flight controls.
@export var track_flight := false
@export var gravity := 39.24

var grid_locked := false
var dynamics: CarDynamics

var contact_source: Node
var skin_override := ""
var spec: Dictionary
var model_id := ""
var speed_mps := 0.0
var max_speed := 75.0
var health := 100.0
var max_health := 100.0
var pickup_boost := 0.0
var fire_drive_seconds := 0.0
var hold_nitro := false
var boost_seconds: float:
	get: return maxf(pickup_boost, 0.1 if hold_nitro else 0.0)
var unlimited_health := false
var stun_remaining := 0.0
var finish_braking := false
var flight_mouse := false
var mouse_flight_preference := false
var flight_rates := Vector3.ZERO
var mouse_axes := Vector2.ZERO

var flight_lane := Transform3D.IDENTITY
var guided_flight := false
var flight_stick := Vector2.ZERO
var acceleration_gain := 0.02
var turn_gain := 1.5
var steering := 0.0
var headlights := false
var menu_protected := false
var chase_camera: Camera3D
var _ai_target := Vector3.ZERO
var _ai_speed := 999.0
var _ai_active := false
var pursuit_input := Vector3.ZERO
var _grip := 1.0
var _turn_rate := 0.0
var _last_impact := 0.0
var _flight_height := 0.0
var _airborne := false
var _flight_origin_y := 0.0
var _skidding := false

func _ready() -> void:
	_build()

func configure(id: String, selected_skin: int = 0, player: bool = false) -> void:
	if not spec.is_empty() and id == vehicle_id and selected_skin == skin and player == player_controlled:
		return
	vehicle_id = id
	skin = selected_skin
	player_controlled = player
	if is_node_ready():
		_build()

func _build() -> void:
	spec = Catalog.resolve(vehicle_id)
	if not skin_override.is_empty(): spec.textures.skin1 = skin_override
	model_id = spec.model
	var levels: Dictionary = spec.get("upgrades", {})
	apply_upgrades(int(levels.get("engine", [0])[0]), int(levels.get("armor", [0])[0]), int(levels.get("handling", [0])[0]))
	health = max_health
	_grip = float(spec.grip)
	$Visual.assemble(spec, skin if skin > 0 else int(spec.skin))
	var proxy := $Visual.proxy as MeshInstance3D
	var center_height := 0.7
	var wheeled: bool = spec.family in ["Cars", "Traffic"]
	if proxy:
		var bounds: AABB = proxy.transform * proxy.get_aabb()
		if wheeled:
			# Godot 4.4's generic convex-vs-convex sweeps stall when the detailed
			# authored proxies touch. Use their exact extents for the contact shape;
			# the solver still integrates mass properties from the full source hull.
			var box := BoxShape3D.new()
			if spec.family=="Traffic" and (player_controlled or has_meta("remote_peer") or has_meta("pursuit_id")):
				# Exported traffic proxies include the tires. Let the four road contacts
				# carry the car instead of catching the bottom edge of that box on curbs.
				var clearance := clampf(bounds.size.y*0.19,0.27,0.65)
				var lift := maxf(0,clearance-bounds.position.y)
				bounds.position.y+=lift
				bounds.size.y-=lift
				if player_controlled:
					center_height=bounds.get_center().y
					spec.camera_offset=[0,-maxf(6.7,bounds.size.z*0.5+3.4+bounds.size.y*0.35),maxf(2.0,bounds.size.y*0.83+0.9)]
					spec.camera_rotation=[79.0,0,0]
			box.size = bounds.size.max(Vector3.ONE * 0.05)
			$Collider.shape = box
			$Collider.transform = Transform3D(Basis.IDENTITY, bounds.get_center())
		else:
			$Collider.shape = proxy.mesh.create_convex_shape()
			$Collider.transform = proxy.transform
			$Collider.position.y -= bounds.position.y
		if spec.family!="Traffic" or not player_controlled: center_height = maxf(0.1, proxy.position.y)
	if proxy and spec.get("br5",false):
		var box: AABB=proxy.transform*proxy.get_aabb()
		center_height=box.get_center().y
		spec.camera_offset=[0,-maxf(6.7,box.size.z*0.5+3.4+box.size.y*0.35),maxf(2,box.size.y*0.83+0.9)]
		spec.camera_rotation=[79.0,0,0]
	if model_id=="BR5_Horse":
		var capsule:=CapsuleShape3D.new()
		capsule.height=2.15
		capsule.radius=0.5375
		$Collider.shape=capsule
		$Collider.transform=Transform3D(Basis.IDENTITY,Vector3.UP*capsule.height*0.5)
		floor_snap_length=0.25
	dynamics = CarDynamics.new() if wheeled else null
	if dynamics:
		dynamics.setup(self, proxy, $Visual.wheels)
	_airborne = spec.family == "Planes"
	_flight_origin_y = position.y
	_flight_height = position.y
	if is_instance_valid(chase_camera):
		chase_camera.free()
	if player_controlled:
		chase_camera = ChaseCamera.new()
		add_child(chase_camera)
		chase_camera.follow(self, spec, center_height)
	$Audio.setup(model_id, spec.family, player_controlled)

func apply_upgrades(engine: int, armor: int, handling: int) -> void:
	if spec.is_empty():
		spec = Catalog.resolve(vehicle_id)
	max_speed = float(spec.maxspeed) + engine * (3.0 / 3.6)
	acceleration_gain = float(spec.accgain) + engine * 0.001
	# BR5 long-wheelbase vehicles specify extra steering torque to overcome their yaw inertia.
	var turn_ceiling := maxf(1.75,float(spec.turngain)+0.25) if spec.get("br5",false) else 1.75
	turn_gain = minf(turn_ceiling, float(spec.turngain) + handling * 0.05)
	var remaining := health / max_health
	max_health = float(spec.get("health", 100)) + armor * 50.0
	health = max_health * remaining

func set_ai_target(point: Vector3, desired_speed: float = 999.0) -> void:
	_ai_target = point
	_ai_speed = desired_speed
	_ai_active = true

func add_boost(seconds: float) -> void:
	pickup_boost = maxf(pickup_boost, seconds)

func repair() -> void:
	health = max_health
	stun_remaining = 0

func take_damage(amount: float, forced_elimination := false) -> void:
	if menu_protected and not forced_elimination: return
	if health <= 0.0 or amount <= 0.0 or (player_controlled and not has_meta("mission_vulnerable") and not has_meta("minigame") and Campaign.cheat("infinite_health", unlimited_health)):
		return
	var before := damage_stage()
	health = maxf(0.0, health - amount)
	var after := damage_stage()
	if after != before and after in [1, 2]:
		$Audio.damage_transition(after)
	damaged.emit(amount)
	if health <= 0.0:
		driving_enabled = false
		if model_id=="Police": $Audio.patrol_siren(false)
		destroyed.emit()

func damage_stage() -> int:
	var fraction := health / max_health
	return 3 if health <= 0.0 else (2 if fraction < 0.3 else (1 if fraction < 0.6 else 0))

## The custom chassis exchanges equal and opposite impulses with another car.
func contact_velocity(point: Vector3) -> Vector3:
	return velocity + dynamics.angular_velocity.cross(point - to_global(dynamics.center)) if dynamics else velocity

func inverse_mass_at(point: Vector3, axis: Vector3) -> float:
	if not dynamics: return 1.0/float(spec.mass)
	var arm := point - to_global(dynamics.center)
	var response := dynamics._angular_response(global_basis, arm.cross(axis)).cross(arm)
	return (1.0 + axis.dot(response)) / float(spec.mass)

func apply_car_impulse(impulse: Vector3, point: Vector3, other: Node = null) -> void:
	var impulse_per_mass := impulse / float(spec.mass)
	velocity += impulse_per_mass
	if dynamics:
		dynamics.angular_velocity += dynamics._angular_response(global_basis, (point - to_global(dynamics.center)).cross(impulse_per_mass))
	if impulse.length_squared() > 4:
		contact_source=other
		physical_impacted.emit()
		contact_source=null

# BR5 boss masses are used by the impulse solver. BR4 crash HP was tuned for
# chassis of about three tonnes; reusing boss mass here charged damage twice.
func crash_mass() -> float:
	return minf(float(spec.mass),3000.0) if spec.get("br5",false) else float(spec.mass)

func collision_feedback(impact_amount: float, approach_speed: float, allow_damage := true, other: Node = null) -> void:
	if impact_amount >= 0.2 and approach_speed >= 1.5:
		$Audio.impact(impact_amount)
		presentation_event.emit("impact",impact_amount)
	if allow_damage and approach_speed > 5.0 and health>0:
		take_damage(impact_amount)
		if health<=0 and is_instance_valid(other): wrecked_in_collision.emit(other)

func respawn_at(pose: Transform3D) -> void:
	global_transform = pose.orthonormalized()
	stop_motion()
	pickup_boost = 0.0
	hold_nitro = false
	finish_braking = false
	flight_stick = Vector2.ZERO
	flight_rates=Vector3.ZERO
	mouse_axes = Vector2.ZERO

	reset_physics_interpolation()
	if is_instance_valid(chase_camera):
		chase_camera.reset_follow()

func set_grid_locked(locked: bool) -> void:
	grid_locked = locked
	if locked:
		stop_motion()

func stop_motion() -> void:
	if dynamics:
		dynamics.reset()
	_skidding = false
	if not spec.is_empty():
		_grip = float(spec.grip)
		if dynamics:
			dynamics.grip = _grip
		$Audio.drive(0.0, false, false)
	velocity = Vector3.ZERO
	speed_mps = 0.0
	_turn_rate = 0.0
	steering = 0.0
	_flight_origin_y = position.y
	_flight_height = position.y

func begin_finish_braking() -> void:
	driving_enabled = false
	finish_braking = true
	hold_nitro = false
	pickup_boost = 0.0
	release_mouse()

func release_mouse(keep_capture := false) -> void:
	if is_instance_valid(chase_camera): chase_camera.release_aim_pointer(keep_capture)
	if flight_mouse:
		flight_mouse = false
		mouse_axes = Vector2.ZERO

		flight_rates = Vector3.ZERO
		if not keep_capture: Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _exit_tree() -> void:
	release_mouse()

func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT or not event.pressed:
		return
	if aiming_special() or not accepts_player_input() or health <= 0 or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		return
	var steer_plane := _airborne and Campaign.cheat("mouse_flight")
	if not steer_plane and not has_meta("turret_yaw"):
		return
	var tools = get_node_or_null("/root/DebugTools")
	var photo = get_node_or_null("/root/PhotoMode")
	if (tools and tools.dock) or (photo and is_instance_valid(photo.camera)):
		return
	flight_mouse = steer_plane
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	get_viewport().set_input_as_handled()

const CapturedPointer := preload("res://vehicles/captured_pointer.gd")

func _input(event: InputEvent) -> void:
	if aiming_special() or not accepts_player_input() or not can_process() or (not _airborne and not has_meta("turret_yaw")):
		return
	var photo = get_node_or_null("/root/PhotoMode")
	if photo and is_instance_valid(photo.camera):
		return
	if has_meta("turret_yaw"):
		if event is InputEventKey and event.keycode == KEY_ESCAPE and event.pressed and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			get_viewport().set_input_as_handled()
		return
	if flight_mouse and event is InputEventKey and event.keycode == KEY_ESCAPE and event.pressed:
		release_mouse()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("flight_mouse_toggle") and Campaign.cheat("mouse_flight"):
		if flight_mouse:
			release_mouse()
		else:
			flight_mouse = true
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and flight_mouse and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var movement := CapturedPointer.movement(event, get_viewport())
		mouse_axes.x = clampf(mouse_axes.x + movement.x * get_viewport().get_final_transform().get_scale().x * 0.006,-1,1)
		# Captured pointers have no absolute position. Track a virtual viewport Y.
		mouse_axes.y = clampf(mouse_axes.y + movement.y * 2.0 / maxf(1,get_viewport().get_visible_rect().size.y),-1,1)

func set_flight_lane(center: Vector3, facing: Basis) -> void:
	guided_flight = Campaign.cheat("guided_flight",false)
	flight_lane = Transform3D(facing, center)

func aiming_special() -> bool:
	return has_meta("orbital_targeting") or has_meta("br5_gunner") or has_meta("br5_guidance")

func accepts_player_input() -> bool:
	if not player_controlled or not driving_enabled or get_meta("input_suspended",false):
		return false
	var online = get_node_or_null("/root/Online")
	return not online or (not online.typing and (not online.commands or not online.commands.watching))

func controls() -> Vector3:
	if finish_braking:
		return Vector3(0.0, float(speed_mps < -0.8), float(speed_mps > 0.8))
	if not driving_enabled or health <= 0.0:
		return Vector3.ZERO
	if player_controlled:
		if not accepts_player_input(): return Vector3.ZERO
		var axes := Vector3(Input.get_axis("steer_left", "steer_right"), Input.get_action_strength("accelerate"), Input.get_action_strength("brake"))
		if flight_mouse and not aiming_special():
			axes.x = clampf(axes.x + mouse_axes.x, -1.0, 1.0)
			axes.y = maxf(axes.y, maxf(0.0, -mouse_axes.y))
			axes.z = maxf(axes.z, maxf(0.0, mouse_axes.y))
		return axes
	if has_meta("pursuit_id"): return pursuit_input
	if not _ai_active:
		return Vector3.ZERO
	var local := to_local(_ai_target)
	var angle := atan2(local.x, -local.z)
	var turn := clampf(angle / 0.50, -1.0, 1.0)
	var target_speed := minf(_ai_speed, max_speed / (1.0 + absf(angle) * 1.55))
	return Vector3(turn, float(speed_mps < target_speed), float(speed_mps > target_speed + 3.0))

func _physics_process(delta: float) -> void:
	if grid_locked:
		return
	if player_controlled and _airborne and not aiming_special():
		var enabled := Campaign.cheat("mouse_flight")
		if enabled != mouse_flight_preference:
			mouse_flight_preference = enabled
			if enabled and driving_enabled:
				flight_mouse = true
				if not is_instance_valid(get_node_or_null("/root/DebugTools")) or not get_node("/root/DebugTools").dock:
					Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			else:
				release_mouse()
	fire_drive_seconds=maxf(0.0,fire_drive_seconds-delta)
	hold_nitro = accepts_player_input() and health > 0 and Input.is_action_pressed("nitro") and Campaign.cheat("infinite_nitro", "Trophy" in Campaign.state.get("collected", []))
	var drive := controls()
	if stun_remaining>0:
		stun_remaining=maxf(0,stun_remaining-delta)
		if health>0 and driving_enabled and not finish_braking:
			drive=Vector3(sin(stun_remaining*10.0),0.7,0)
	mouse_axes.x = move_toward(mouse_axes.x,0,delta*1.5)
	if finish_braking and absf(speed_mps) <= 1.0:
		velocity -= global_basis.x * velocity.dot(global_basis.x)
		velocity -= global_basis.z * velocity.dot(global_basis.z)
		speed_mps = 0.0
		drive = Vector3.ZERO
	if dynamics:
		var sliding := accepts_player_input() and Input.is_action_pressed("handbrake")
		dynamics.simulate(self, delta, drive, sliding)
		speed_mps = velocity.dot(-global_basis.z)
		_skidding = dynamics.skid
		steering = move_toward(steering, drive.x, delta / 0.0333 * 0.1)
	elif aerobatic():
		_free_flight(delta,drive)
	elif guided_flight and _airborne and driving_enabled:
		_drive_flight_lane(delta, drive)
	else:
		_drive_boat_or_aircraft(delta, drive)
	_update_presentation(delta, drive)

func aerobatic() -> bool:
	return player_controlled and flight_mouse and _airborne and model_id!="Apache" and driving_enabled and health>0 and not finish_braking and not guided_flight

func _free_flight(dt: float,drive: Vector3) -> void:
	var input_ok:=accepts_player_input() and not aiming_special() and not DebugTools.dock
	var rates:=Vector3.ZERO
	if input_ok:
		# Body-local rates keep the controls usable past vertical and inverted.
		var keys := Input.get_axis("steer_left","steer_right")
		var keys_roll := Campaign.cheat("flight_keys_roll")
		var yaw := mouse_axes.x if keys_roll else keys
		var roll := keys if keys_roll else mouse_axes.x
		rates = Vector3(drive.z-drive.y, -yaw, -roll) * AEROBATIC_RATES
	flight_rates = flight_rates.lerp(rates, 1.0-exp(-5.0*dt))
	var spin:=flight_rates.length()
	if spin>0.0001: global_basis=(global_basis*Basis(flight_rates/spin,spin*dt)).orthonormalized()
	var nose:=-global_basis.z
	var limit:=max_speed+(35.0 if boost_seconds>0 else 0.0)
	if input_ok and Input.is_action_pressed("flight_shift"): limit*=0.42
	var speed:=lerpf(velocity.length(),limit,1-exp(-dt*1.6))
	velocity=velocity.lerp(nose*speed,1-exp(-dt*9.0))
	var incoming:=velocity
	move_and_slide()
	_last_impact=maxf(0,_last_impact-dt)
	for i in get_slide_collision_count():
		var impact:=-incoming.dot(get_slide_collision(i).get_normal())
		if impact>12 and _last_impact<=0:
			collision_feedback(impact*0.16,impact)
			_last_impact=0.6
			break
	speed_mps=velocity.dot(nose)
	steering=clampf(-flight_rates.z/AEROBATIC_RATES.z,-1,1)
	_flight_height=global_position.y

func _drive_flight_lane(delta: float, drive: Vector3) -> void:
	var ticks := delta * TEMPO
	var ahead := -flight_lane.basis.z
	ahead.y = 0.0
	if ahead.length_squared() < 0.001:
		ahead = -global_basis.z
	ahead = ahead.normalized()
	global_basis = global_basis.orthonormalized().slerp(Basis.looking_at(ahead),1.0-pow(0.55,ticks))
	var right := ahead.cross(Vector3.UP)
	var from_lane := global_position - flight_lane.origin
	var lateral := from_lane.dot(right)
	var steer := drive.x if absf(lateral) < 60 or signf(drive.x) != signf(lateral) else 0.0
	var climb := drive.z - drive.y
	if from_lane.y < -20.0 and climb < 0 or from_lane.y > 100.0 and climb > 0:
		climb = 0.0
	flight_stick.x = clampf(flight_stick.x + steer*0.1*ticks,-1,1) if absf(steer)>0.001 else flight_stick.x*pow(0.9,ticks)
	if flight_mouse: flight_stick.y=climb
	else: flight_stick.y = clampf(flight_stick.y + climb*0.1*ticks,-1,1) if absf(climb)>0.001 else flight_stick.y*pow(0.1,ticks)
	var speed := velocity.dot(ahead)
	var limit := max_speed + (35.0 if boost_seconds > 0.0 else 0.0)
	var gain := (limit - speed) * acceleration_gain
	if accepts_player_input() and Input.is_action_pressed("flight_shift"):
		gain += (-limit/1.1-speed)*float(spec.brakegain)
	velocity += (ahead*gain + right*flight_stick.x + Vector3.UP*flight_stick.y)*2.0*ticks
	velocity *= pow(1.0-float(spec.drag),ticks)
	var incoming := velocity
	move_and_slide()
	_last_impact = maxf(0.0,_last_impact-delta)
	for i in get_slide_collision_count():
		var hit := get_slide_collision(i)
		var impact := -incoming.dot(hit.get_normal())
		if impact > 12 and _last_impact <= 0.0:
			collision_feedback(impact * 0.16, impact)
			_last_impact = 0.6
			break
	speed_mps = velocity.dot(-global_basis.z)
	steering = steer

func _drive_boat_or_aircraft(delta: float, drive: Vector3) -> void:
	var ticks := delta * TEMPO
	var forward := -global_basis.z.normalized()
	var right := global_basis.x.normalized()
	speed_mps = velocity.dot(forward)
	var limit := max_speed + (35.0 if boost_seconds > 0.0 else 0.0)
	var power := 1.0 if is_on_floor() or _airborne else 0.0
	var throttle := drive.y
	var reverse := drive.z
	var plane := _airborne and (model_id != "Apache" or track_flight)
	if plane and driving_enabled:
		throttle = 1.0
		reverse = 0.0
	var brake_gain := float(spec.brakegain)
	# Advanced Car initializes reverse from brakegain; decGain is a separate source field.
	var longitudinal := ((limit - speed_mps) * acceleration_gain * throttle
		+ (-limit * 0.5 - speed_mps) * brake_gain * reverse) * power
	if plane and driving_enabled:
		# [PS] Plane Track applies forward impulse continuously with coefficient two.
		longitudinal = 2.0 * (limit - speed_mps) * acceleration_gain
		if accepts_player_input() and Input.is_action_pressed("flight_shift"):
			longitudinal += 2.0 * (-limit / 1.1 - speed_mps) * float(spec.brakegain)
	velocity += forward * longitudinal * ticks
	var sliding := accepts_player_input() and Input.is_action_pressed("handbrake")
	if sliding:
		_grip = float(spec.driftgrip)
	_grip = move_toward(_grip, float(spec.grip), 0.1 * ticks)
	_skidding = _grip < float(spec.grip)
	velocity -= right * velocity.dot(right) * minf(1.0, _grip * ticks * power)
	var vertical := velocity.y
	velocity *= pow(1.0 - float(spec.drag) * power, ticks)
	velocity.y = vertical
	steering = move_toward(steering, drive.x, ticks * 0.1)
	var turn_fraction := minf(1.0, absf(speed_mps) / (max_speed * 0.225))
	if _airborne:
		turn_fraction = 1.0
	var yaw_speed := -drive.x * turn_gain * turn_fraction
	if speed_mps < 0.0:
		yaw_speed *= -1.0
	if (speed_mps < -0.1 and throttle > 0.0) or (speed_mps > 0.1 and reverse > 0.0):
		yaw_speed = 0.0
	_turn_rate = lerpf(_turn_rate, yaw_speed * power, 1.0 - exp(-7.0 * delta))
	rotate_y(_turn_rate * delta)
	if _airborne:
		_fly(delta, drive, plane, sliding)
	else:
		if is_on_floor() and velocity.y <= 0.0:
			velocity.y = -0.5
		else:
			velocity.y -= gravity * delta
	var incoming := velocity
	move_and_slide()
	_last_impact = maxf(0.0, _last_impact - delta)
	for i in get_slide_collision_count():
		var hit := get_slide_collision(i)
		var impact := -incoming.dot(hit.get_normal())
		if impact > 12.0 and absf(hit.get_normal().y) < 0.55 and _last_impact == 0.0:
			velocity += hit.get_normal() * impact * float(spec.restitution) * 0.35
			take_damage((impact - 12.0) * 0.75)
			_last_impact = 0.6
	speed_mps = velocity.dot(-global_basis.z)

func _update_presentation(delta: float, drive: Vector3) -> void:
	pickup_boost = maxf(0.0, pickup_boost - delta)
	if accepts_player_input() and InputMap.has_action("lights") and Input.is_action_just_pressed("lights"):
		headlights = not headlights
	var bank := deg_to_rad(float(spec.banking)) * steering * minf(absf(speed_mps) / 20.0, 1.0)
	var pitch := 0.0
	if not dynamics and is_on_floor() and not _airborne:
		var normal := global_basis.inverse() * get_floor_normal()
		pitch = atan2(normal.z, normal.y)
		bank += atan2(-normal.x, normal.y)
	if _airborne:
		bank = 0.0 if aerobatic() else -deg_to_rad(25.0) * drive.x
		pitch = 0.0 if aerobatic() else deg_to_rad(15.0) * (drive.z - drive.y)
		$Visual.rotation.x = lerp_angle($Visual.rotation.x, pitch, 1.0 - pow(0.9, delta * TEMPO))
		$Visual.rotation.z = lerp_angle($Visual.rotation.z, bank, 1.0 - pow(0.8333 if absf(drive.x) > 0.01 else 0.9, delta * TEMPO))
	else:
		$Visual.rotation.x = lerp_angle($Visual.rotation.x, pitch, 1.0 - exp(-12.0 * delta))
		$Visual.rotation.z = lerp_angle($Visual.rotation.z, bank, 1.0 - exp(-8.0 * delta))
	if model_id == "Police": $Audio.patrol_siren(headlights)
	$Visual.update_parts(delta, speed_mps, steering, float(spec.maxwheelturn), headlights, drive.z > 0.0)
	var horn := accepts_player_input() and InputMap.has_action("horn") and Input.is_action_just_pressed("horn")
	if horn: presentation_event.emit("horn",1.0)
	$Audio.drive(absf(speed_mps) / max_speed, _skidding, horn)

func _fly(delta: float, drive: Vector3, plane: bool, descending: bool) -> void:
	if not driving_enabled:
		velocity.y = 0.0
		return
	if accepts_player_input():
		var climb := drive.z - drive.y if plane else float(InputMap.has_action("fire_special") and Input.is_action_pressed("fire_special")) - float(descending)
		_flight_height = _flight_height + climb * delta * 18.0
		if InputMap.has_action("strafe_left") and InputMap.has_action("strafe_right") and model_id == "Apache":
			velocity += global_basis.x * Input.get_axis("strafe_left", "strafe_right") * 30.0 * delta
	elif _ai_active:
		_flight_height = _ai_target.y
	velocity.y = clampf((_flight_height - global_position.y) * 3.0, -25.0, 25.0)
