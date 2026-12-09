extends RefCounted

## [PS] Advanced Car applies impulses once per Director frame. [PS] Physics
## then advances 0.0333 s in four substeps. Inputs and gain conversions use
## that time base while Godot supplies continuous collision queries.
const SOURCE_STEP := 0.0333
const SUBSTEP := SOURCE_STEP / 4.0
const ARM_ORDER := ["LF", "RF", "LB", "RB"]

var angular_velocity := Vector3.ZERO
var contacts := 0
var normal := Vector3.UP
var center := Vector3(0, 0.65, 0)
var inverse_inertia := Vector3.ONE
var spring_length := 0.75
var grip := 1.25
var surface_grip := 1.0
var skid := false
var wheels: Array[MeshInstance3D] = []
var wheel_y := PackedFloat32Array()
var radii := PackedFloat32Array()
var arms := PackedVector3Array()
var upright_time := 0.0
var _ray := PhysicsRayQueryParameters3D.new()
var _support := PackedFloat32Array()
var _bump_left := PackedFloat32Array()
var _spring_velocity := Vector3.ZERO
var _spring_rotation := Vector3.ZERO
var _impact_wait := 0.0
var _prop_reactions: Dictionary = {}
var driven_axles := false
var hd_springs := PackedFloat32Array()
var horse_jump_held := false
var _curb_height := 0.22
var _belly_height := 0.12

func setup(body, proxy: MeshInstance3D, parts: Array) -> void:
	wheels.clear()
	for suffix in ARM_ORDER:
		for w in parts:
			if str(w.name).ends_with(suffix):
				wheels.append(w)
				break
	var bounds := AABB(Vector3(-0.9, 0.18, -1.8),Vector3(1.8, 1.1, 3.6))
	if proxy:
		bounds = proxy.transform * proxy.get_aabb()
	_compute_inertia(proxy, bounds)
	_belly_height = bounds.position.y
	spring_length = maxf(0.35, (proxy.position.y if proxy else center.y) + float(body.spec.hoveroffset))
	if body.spec.get("br5",false) and not wheels.is_empty():
		# BR5 CarScript measures each tire radius and uses the configured local COM height.
		wheels.assign(parts)
		center=Vector3.ZERO
		for wheel in wheels: center.z+=wheel.position.z/wheels.size()
		center.y=body.spec.comy
	var half_track := bounds.size.x * 0.4
	var half_base := bounds.size.z * 0.32
	if wheels.size() == 4:
		half_track = (absf(wheels[0].position.x) + absf(wheels[1].position.x)) * 0.5
		half_base = (absf(wheels[1].position.z) + absf(wheels[3].position.z)) * 0.5
	arms = PackedVector3Array([Vector3(-half_track,0,-half_base),Vector3(half_track,0,-half_base),
		Vector3(-half_track,0,half_base),Vector3(half_track,0,half_base)])
	driven_axles=body.spec.family=="Traffic" and (body.player_controlled or body.has_meta("remote_peer"))
	if driven_axles:
		var front := INF
		var rear := -INF
		var radius := 0.36
		for axle in parts:
			var axle_box: AABB=axle.transform*axle.get_aabb()
			radius=maxf(radius,axle_box.size.y*0.5)
			front=minf(front,axle_box.get_center().z)
			rear=maxf(rear,axle_box.get_center().z)
		if front<rear:
			for i in 4: arms[i].z=(front if i<2 else rear)-center.z
		spring_length=center.y+0.16
		_belly_height=body.get_node("Collider").position.y-body.get_node("Collider").shape.size.y*0.5
		_curb_height=clampf(radius*0.95,0.34,0.68)
	wheel_y.resize(wheels.size())
	radii.resize(wheels.size())
	for i in wheels.size():
		wheel_y[i] = wheels[i].position.y
		radii[i] = (wheels[i].transform * wheels[i].get_aabb()).size.y * 0.5
	if not radii.is_empty():
		_curb_height = clampf(radii[0] * 0.85, 0.16, 0.4)
	if body.spec.get("br5",false) and not wheels.is_empty():
		arms.resize(wheels.size())
		hd_springs.resize(wheels.size())
		for i in wheels.size():
			arms[i]=Vector3(wheels[i].position.x,radii[i],wheels[i].position.z)-center
			hd_springs[i]=radii[i]+float(body.spec.hoveroffset)
		_curb_height=maxf(0.31,_curb_height)
	_support.resize(arms.size())
	_bump_left.resize(arms.size())
	_ray.collision_mask = body.collision_mask
	_ray.exclude = [body.get_rid()]
	_ray.hit_back_faces = true
	grip = float(body.spec.grip)
	reset()

func _compute_inertia(proxy: MeshInstance3D, bounds: AABB) -> void:
	var size := bounds.size
	var moment := Vector3(size.y*size.y + size.z*size.z, size.x*size.x + size.z*size.z,
		size.x*size.x + size.y*size.y) / 12.0
	center = bounds.get_center()
	if proxy:
		# Integrate a uniform-density hull as signed tetrahedra. Dividing by its
		# volume yields inertia per kilogram, matching Lingo's mass-scaled impulses.
		var faces := proxy.mesh.get_faces()
		var volume := 0.0
		var first := Vector3.ZERO
		var square := Vector3.ZERO
		for i in range(0, faces.size(), 3):
			var a := proxy.transform * faces[i]
			var b := proxy.transform * faces[i+1]
			var c := proxy.transform * faces[i+2]
			var v := a.dot(b.cross(c)) / 6.0
			volume += v
			first += (a+b+c) * (v/4.0)
			square += (a*a+b*b+c*c+a*b+b*c+c*a) * (v/10.0)
		if absf(volume) > 0.01:
			var centroid := first / volume
			var variance := square / volume - centroid*centroid
			if bounds.has_point(centroid) and variance[variance.min_axis_index()] > 0.0:
				center = centroid
				moment = Vector3(variance.y+variance.z,variance.x+variance.z,variance.x+variance.y)
	inverse_inertia = Vector3.ONE / moment.max(Vector3.ONE * 0.08)

func reset() -> void:
	skid = false
	angular_velocity = Vector3.ZERO
	contacts = 0
	upright_time = 0.0
	_bump_left.fill(0)
	_support.fill(spring_length)
	_impact_wait = 0.0
	for i in wheels.size():
		wheels[i].position.y = wheel_y[i]

func simulate(body, delta: float, drive: Vector3, handbrake: bool) -> void:
	if body.model_id=="BR5_Horse":
		# HorseScript uses a character motor, turns at 60 degrees/s and jumps on drift.
		var speed: float=body.velocity.dot(-body.global_basis.z)
		body.rotate_y(-drive.x*deg_to_rad(60)*delta*(-1 if speed < -0.1 else 1))
		var limit: float=body.max_speed+(35.0 if body.boost_seconds>0 or body.fire_drive_seconds>0 else 0.0)
		var heading: Vector3=-body.global_basis.z
		var goal: Vector3=heading*limit*(drive.y-drive.z*0.5)
		var horizontal: Vector3=body.velocity.slide(Vector3.UP).move_toward(goal,limit*delta)
		body.velocity.x=horizontal.x
		body.velocity.z=horizontal.z
		if body.is_on_floor() and handbrake and not horse_jump_held: body.velocity.y=sqrt(2*body.gravity*2.5)
		else: body.velocity.y-=body.gravity*delta
		horse_jump_held=handbrake
		# Unity's CharacterController steps over low ledges. Sweep the capsule at
		# the raised height before spending the step so a solid wall still stops it.
		var advance: Vector3=horizontal*delta
		if body.is_on_floor() and body.velocity.y<=0 and advance.length_squared()>0.00001:
			var contact:=KinematicCollision3D.new()
			if body.test_move(body.global_transform,advance,contact) and contact.get_normal().y<0.7:
				var up:=Vector3.UP*0.31
				var raised: Transform3D=body.global_transform.translated(up)
				if not body.test_move(body.global_transform,up) and not body.test_move(raised,advance):
					body.global_position+=up
		body.move_and_slide()
		contacts=4 if body.is_on_floor() else 0
		normal=body.get_floor_normal() if contacts>0 else Vector3.UP
		skid=false
		return
	var step_count := maxi(1, ceili(delta / SUBSTEP - 0.025))
	var step := delta / step_count
	_prop_reactions.clear()
	for i in step_count:
		var axes: Basis = body.global_basis.orthonormalized()
		var forward := -axes.z
		var speed: float = body.velocity.dot(forward)
		_suspension(body, axes, step)
		var ticks := step / SOURCE_STEP
		var traction := float(contacts) / arms.size() if axes.y.y > 0.3 else 0.0
		if handbrake:
			grip = float(body.spec.driftgrip)
		grip = move_toward(grip, float(body.spec.grip), 0.1 * ticks)
		skid = traction > 0.0 and grip < float(body.spec.grip)
		body.velocity += _spring_velocity * ticks
		angular_velocity += _spring_rotation * ticks
		if traction > 0:
			var limit: float = body.max_speed + (35.0 if body.boost_seconds > 0.0 or body.fire_drive_seconds>0 else 0.0)
			var gain: float = (limit - speed) * body.acceleration_gain * drive.y
			gain += (-limit * 0.5 - speed) * float(body.spec.brakegain) * drive.z
			body.velocity += forward * gain * traction * ticks
			body.velocity -= axes.x * body.velocity.dot(axes.x) * minf(1.0, grip * surface_grip * traction * ticks)
			body.velocity *= pow(1.0 - float(body.spec.drag), ticks)
			var turn: float = body.turn_gain * minf(1.0, absf(speed) / (body.max_speed * 0.225))
			if turn < 0.05:
				turn = 0.0
			var steer_force := -drive.x * turn * 0.9 * signf(speed)
			if drive.y > 0.0 and speed < 0.0 or drive.z > 0.0 and speed > 0.0:
				steer_force = 0.0
			var compensate := minf(turn, 0.25 + turn * absf(speed) / (body.max_speed * 0.7))
			var yaw_impulse := steer_force - compensate * angular_velocity.dot(axes.y)
			angular_velocity += axes.y * yaw_impulse * inverse_inertia.y * traction * ticks
		body.velocity.y -= body.gravity * step
		angular_velocity *= exp(-1.3 * step)
		if contacts == 0 and angular_velocity.length_squared() < 0.49:
			angular_velocity *= pow(0.7, ticks)
		_integrate_rotation(body, step)
		_sweep(body, step)
		_impact_wait = maxf(0, _impact_wait - step)
	_flush_prop_impulses()
	# The Marauder's four contact meshes are its fixed limbs. The springs still drive its chassis.
	if body.get_node("Visual").animate_wheels:
		_update_wheel_heights(delta)
	if contacts == 0 and absf(body.speed_mps) < 0.25 and body.global_basis.y.dot(Vector3.UP) < 0.3:
		upright_time += delta
		if upright_time > 0.7:
			var front: Vector3 = -body.global_basis.z
			front.y = 0
			if front.length_squared() < 0.01:
				front = Vector3.FORWARD
			body.global_basis = Basis.looking_at(front.normalized())
			body.global_position.y += spring_length
			reset()
	else:
		upright_time = 0.0

func _suspension(body, axes: Basis, step: float) -> void:
	var grip_sum := 0.0
	var was_grounded := contacts >= 2
	contacts = 0
	normal = Vector3.ZERO
	_spring_velocity = Vector3.ZERO
	_spring_rotation = Vector3.ZERO
	var com: Vector3 = body.to_global(center)
	var down := -axes.y
	var space: PhysicsDirectSpaceState3D = body.get_world_3d().direct_space_state
	for i in arms.size():
		var reach:=hd_springs[i] if not hd_springs.is_empty() else spring_length
		var arm := axes * arms[i]
		_ray.from = com + arm
		_ray.to = _ray.from + down * reach
		var hit := space.intersect_ray(_ray)
		var previous := _support[i]
		_bump_left[i] = maxf(0, _bump_left[i] - step)
		_support[i] = reach
		if hit.is_empty() or axes.y.y <= 0.3 or hit.normal.dot(axes.y) < 0.18:
			continue
		var distance := _ray.from.distance_to(hit.position)
		_support[i] = distance
		contacts += 1
		grip_sum += float(hit.collider.get_meta("road_grip",1.0))
		normal += hit.normal
		var point_velocity: Vector3 = body.velocity + angular_velocity.cross(arm)
		var force := float(body.spec.strength) * distance * (spring_length - distance)
		var bump := previous - distance
		if was_grounded and hit.normal.y > 0.96 and bump > 0.10 and bump < _curb_height + 0.04:
			_bump_left[i] = 0.28
		var rebound := point_velocity.dot(axes.y)
		var damping := float(body.spec.damping)
		if _bump_left[i] > 0.0 and rebound > 0.0:
			# A square curb loads an axle in one sample. Absorb the rebound over
			# the suspension stroke; ramps and airborne landings retain normal springs.
			damping *= 1.0 + 5.0 * (_bump_left[i] / 0.28)
		force -= damping * distance * distance * rebound
		if not hd_springs.is_empty(): force=float(body.spec.strength)*(reach-distance)-damping*rebound
		if driven_axles: force=2.1*(spring_length-distance)-0.30*rebound
		var impulse := axes.y * force
		_spring_velocity += impulse
		_spring_rotation += _angular_response(axes, arm.cross(impulse))
	surface_grip = grip_sum/contacts if contacts else 1.0
	normal = normal.normalized() if contacts else Vector3.UP

func _angular_response(axes: Basis, torque_per_mass: Vector3) -> Vector3:
	return axes * (inverse_inertia * (axes.transposed() * torque_per_mass))

func _integrate_rotation(body, step: float) -> void:
	var rate := angular_velocity.length()
	if rate < 0.00001:
		return
	var com: Vector3 = body.to_global(center)
	body.global_basis = (Basis(angular_velocity / rate, rate * step) * body.global_basis).orthonormalized()
	body.global_position = com - body.global_basis * center

func _sweep(body, step: float) -> void:
	var remaining := step
	for i in 3:
		var motion: Vector3 = body.velocity * remaining
		if motion.length_squared() < 0.0000001:
			break
		var hit: KinematicCollision3D = body.move_and_collide(motion, false, 0.005)
		if not hit:
			break
		var n := hit.get_normal()
		var arm: Vector3 = hit.get_position() - body.to_global(center)
		var axis: Basis = body.global_basis
		var other := hit.get_collider()
		if other is StaticBody3D and _clear_curb(body, hit, motion):
			continue
		var prop := other as RigidBody3D
		var peer: bool = other.has_method("apply_car_impulse") and other.get("dynamics") != null
		var other_speed := hit.get_collider_velocity()
		var other_response := 0.0
		var self_mass := float(body.spec.mass)
		if peer:
			other_speed = other.contact_velocity(hit.get_position())
			other_response = self_mass * other.inverse_mass_at(hit.get_position(), n)
		elif prop and not prop.freeze:
			var r := hit.get_position() - prop.global_position
			other_speed = prop.linear_velocity + prop.angular_velocity.cross(r)
			# Changes queued for a native prop become visible at Godot's next solver
			# step. Account for earlier car substeps before evaluating relative speed.
			if _prop_reactions.has(prop):
				var pending: Array = _prop_reactions[prop]
				other_speed += pending[0] / prop.mass + (prop.get_inverse_inertia_tensor() * pending[1]).cross(r)
			other_response = self_mass * (1.0 / prop.mass + n.dot((prop.get_inverse_inertia_tensor()*r.cross(n)).cross(r)))
		var rel: Vector3 = body.velocity + angular_velocity.cross(arm) - other_speed
		#var rel: Vector3 = body.velocity + angular_velocity.cross(arm) - other_speed
		var approach := -rel.dot(n)
		if approach <= 0.0:
			break
		var denominator := 2.0 + other_response + n.dot(_angular_response(axis,arm.cross(n)).cross(arm))
		var surface_bounce := 0.1
		if peer:
			surface_bounce = float(other.spec.restitution)
		elif prop:
			surface_bounce = prop.physics_material_override.bounce if prop.physics_material_override else 0.2
		surface_bounce = 0.0
		# The original specifies restitution on both objects in a contact.
		# A drum or pavement absorbs more momentum than two sprung car bodies.
		var bounce := float(body.spec.restitution) * surface_bounce if approach > 4.0 else 0.0
		var impulse := n * (1.0 + bounce) * approach / maxf(0.1, denominator)
		var tangent := rel.slide(n)
		if tangent.length_squared() > 0.0001:
			var friction := minf(tangent.length() / maxf(1.0, denominator), impulse.length() * float(body.spec.friction))
			impulse -= tangent.normalized() * friction
		body.velocity += impulse
		angular_velocity += _angular_response(axis, arm.cross(impulse))
		if peer:
			other.apply_car_impulse(-impulse * self_mass, hit.get_position(),body)
		elif prop and not prop.freeze:
			if not _prop_reactions.has(prop):
				_prop_reactions[prop] = [Vector3.ZERO, Vector3.ZERO]
			var pending: Array = _prop_reactions[prop]
			var received := -impulse * self_mass
			pending[0] += received
			pending[1] += (hit.get_position() - prop.global_position).cross(received)
		if approach >= 1.5 and _impact_wait == 0.0:
			body.collision_feedback(approach * body.crash_mass() * 0.3333 * 0.0002, approach, true, other)
			_impact_wait = 0.22
		var fraction := 1.0 - clampf(hit.get_travel().length() / motion.length(), 0, 1)
		remaining *= fraction
		if fraction > 0.99:
			break

func _flush_prop_impulses() -> void:
	for prop: RigidBody3D in _prop_reactions:
		var pending: Array = _prop_reactions[prop]
		prop.apply_central_impulse(pending[0])
		prop.apply_torque_impulse(pending[1])

func _clear_curb(body: CharacterBody3D, hit: KinematicCollision3D, motion: Vector3) -> bool:
	if contacts < 2 or body.global_basis.y.y < 0.8 or absf(hit.get_normal().y) > 0.4:
		return false
	var toward := motion.slide(Vector3.UP).normalized()
	if toward.length_squared() < 0.1:
		return false
	# Probe for the top before lifting the hull. A low sidewalk has a walkable
	# top inside wheel travel; a wall or an overhang cannot pass this check.
	var ground_y: float=body.global_position.y+center.y
	for i in arms.size(): ground_y+=(arms[i].y-_support[i])/arms.size()
	var probe := hit.get_position() + toward * 0.09
	_ray.from = Vector3(probe.x, ground_y + _curb_height + 0.02, probe.z)
	_ray.to = Vector3(probe.x, ground_y - 0.04, probe.z)
	var top := body.get_world_3d().direct_space_state.intersect_ray(_ray)
	if top.is_empty() or top.normal.y < 0.75:
		return false
	var height: float = top.position.y - ground_y
	if height < 0.025 or height > _curb_height:
		return false
	var lift := clampf(top.position.y - (body.global_position.y + _belly_height) + 0.012, 0, _curb_height)
	if lift < 0.001 or body.test_move(body.global_transform, Vector3.UP * lift, null, 0.003):
		return false
	body.global_position.y += lift
	return true

func _update_wheel_heights(delta: float) -> void:
	for i in wheels.size():
		# Wheels stay on the contact patch while the sprung chassis heaves.
		var height := center.y + arms[i].y - _support[i] + radii[i]
		wheels[i].position.y = lerpf(wheels[i].position.y, height, 1.0 - exp(-35.0 * delta))
