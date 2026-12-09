extends Node3D

signal wrecked(id: String)
signal pickup(id: String, kind: String)
var loot: Array[Sprite3D] = []
@export var visible_range := 235.0
@export var cruising_speed := 14.4
var fleet: Array[Dictionary] = []
var player
var arena
var pursuit
var world_sync
var player_protected := false
var night_lights := false
var stream_per_frame := false
var last_spawn_frame := -1

func build(region: String, driver, combat) -> void:
	player = driver
	stream_per_frame = OS.has_feature("web") and get_parent().is_in_group("online_game")
	_update_lights()
	Campaign.settings_changed.connect(_update_lights)
	arena = combat
	var paths: Array = JSON.parse_string(FileAccess.get_file_as_string("res://campaign/data/World%s_traffic.json" % region))
	for lane in paths:
		if lane.points.size() < 2:
			continue
		var points := PackedVector3Array()
		for point in lane.points:
			points.append(Vector3(point[0],point[1],point[2]))
		for i in lane.cars.size():
			var spec: Array = lane.cars[i]
			var step := -1 if str(spec[1]).begins_with("left") else 1
			var index := int(float(i) * points.size() / lane.cars.size())
			var offset := (2.5 if str(spec[1]).ends_with("1") else 6.5) * step
			fleet.append({"slot":fleet.size(),"id":spec[0],"skin":int(spec[2]),"points":points,"step":step,"offset":offset,
				"index":index,"pos":points[index],"unit":null,"released":false,"loose":null,"dead":false,"provoked":false,"cooldown":0.0})

func _update_lights() -> void:
	night_lights = Campaign.BUILD.time_of_day == "Night" and Campaign.state.settings.get("effects","medium") == "high"

func _physics_process(delta: float) -> void:
	if not is_instance_valid(player):
		return
	if not player_protected:
		_collect_loot()
	var replica: bool = world_sync != null and not world_sync.is_master()
	for car in fleet:
		if car.get("dispatched",false): continue
		if replica and (not world_sync.streamed_slots.has(car.slot) or not car.get("net_seen",false)):
			if is_instance_valid(car.unit): car.unit.queue_free()
			car.unit = null
			car.loose = null
			car.released = false
			continue
		if car.dead:
			continue
		if is_instance_valid(car.unit): car.unit.stun_remaining=maxf(0,car.unit.stun_remaining-delta)
		if car.released:
			_update_released(car, delta)
			continue
		var points: PackedVector3Array = car.points
		var index := posmod(int(car.index) + int(car.step),points.size())
		var next := points[index]
		var along := points[index] - points[int(car.index)]
		var right := along.normalized().cross(Vector3.UP) * int(car.step)
		next += right * float(car.offset)
		var pos: Vector3 = car.pos
		var direction := pos.direction_to(next)
		car.pos = pos.move_toward(next,cruising_speed * delta)
		if pos.distance_to(next) < cruising_speed * delta + 0.1:
			car.index = index
		if not in_streaming_range(pos,visible_range):
			if is_instance_valid(car.unit):
				car.unit.queue_free()
				car.unit = null
			continue
		if not is_instance_valid(car.unit):
			# Loading several distinct vehicle models on one browser frame can
			# interrupt the network service. The lane simulation above keeps moving.
			if stream_per_frame and last_spawn_frame == Engine.get_process_frames():
				continue
			last_spawn_frame = Engine.get_process_frames()
			spawn_unit(car)
		var body: CharacterBody3D = car.unit
		body.velocity = direction * cruising_speed
		var motion: Vector3 = car.pos - body.global_position
		var contact: KinematicCollision3D
		if replica: body.global_position = car.pos
		else: contact = body.move_and_collide(motion, false, 0.005)
		if contact:
			_lane_impact(car,contact)
			if car.released:
				continue
		if direction.length_squared() > 0.01 and absf(direction.y) < 0.98:
			body.basis = body.basis.orthonormalized().slerp(Basis.looking_at(direction),minf(1.0,delta*8.0))
		var visual = body.get_node("Visual")
		visual.update_parts(delta, cruising_speed, 0.0, 0.0, night_lights, false)
		if visual.turret:
			_update_patrol(car,visual,delta)

func in_streaming_range(pos: Vector3, distance: float) -> bool:
	if pos.distance_squared_to(player.global_position) <= distance*distance:
		return true
	return world_sync != null and world_sync.near_guest(pos,distance)

func spawn_unit(car: Dictionary) -> void:
	var unit = load("res://vehicles/vehicle.tscn").instantiate()
	unit.configure(car.id,car.skin,false)
	unit.set_meta("traffic_slot",int(car.slot))
	unit.position = car.pos
	unit.collision_layer = 4
	unit.collision_mask = 6
	add_child(unit)
	unit.set_physics_process(false)
	unit.destroyed.connect(_destroy.bind(car))
	if pursuit: unit.wrecked_in_collision.connect(pursuit.credit.bind(4))
	unit.physical_impacted.connect(_release.bind(car))
	unit.damaged.connect(_on_damage.bind(car))
	car.unit = unit
	if world_sync and not world_sync.is_master() and world_sync.fleet_health.get(car.slot,-1.0)>=0:
		unit.health = world_sync.fleet_health[car.slot]
	arena.register_vehicle(unit,car.id,{"primary":"None","secondary":"None"})

## Guided traffic tests other vehicles on its own sweep, so a stationary player
## or an oncoming traffic car can initiate the collision from either side.
func _lane_impact(car: Dictionary, hit: KinematicCollision3D) -> void:
	var unit = car.unit
	var other := hit.get_collider()
	var point := hit.get_position()
	var normal := hit.get_normal()
	var peer: bool = other.has_method("apply_car_impulse") and other.get("dynamics") != null
	var other_speed: Vector3 = other.contact_velocity(point) if peer else hit.get_collider_velocity()
	var approach: float = -(unit.contact_velocity(point)-other_speed).dot(normal)
	if approach > 0.2:
		var inverse_mass: float = unit.inverse_mass_at(point,normal)
		if peer:
			inverse_mass += other.inverse_mass_at(point,normal)
		elif other is RigidBody3D:
			inverse_mass += 1.0 / other.mass
		var impulse := normal * approach * 1.25 / maxf(inverse_mass, 0.00001)
		unit.apply_car_impulse(impulse,point,other)
		if peer:
			other.apply_car_impulse(-impulse,point,unit)
		elif other is RigidBody3D:
			other.apply_impulse(-impulse,point-other.global_position)
		unit.collision_feedback(approach * unit.crash_mass() * 0.3333 * 0.0002,approach,true,other)
	_release(car,other)

func _on_damage(_amount: float, car: Dictionary) -> void:
	_release(car)

func _release(car: Dictionary, source: Node = null) -> void:
	if car.dead or car.released:
		return
	if world_sync and world_sync.intercept_bump(car):
		return
	if pursuit and pursuit.ambient_contact(car,source): return
	car.released = true
	car.provoked = true
	_attach_loose_body.call_deferred(car)

func _attach_loose_body(car: Dictionary) -> void:
	if car.dead or not is_instance_valid(car.unit) or car.unit.is_queued_for_deletion():
		return
	var unit = car.unit
	var source: CollisionShape3D = unit.get_node("Collider")
	# Traffic Manager drops waypoint guidance and enables a prop body after a hit.
	# Keep its actor as parent for health, targeting and authored death effects.
	var loose := RigidBody3D.new()
	loose.name = "DisplacedTraffic"
	loose.mass = float(unit.spec.mass)
	loose.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	loose.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	loose.linear_damp = 0.0
	loose.angular_damp = 0.0
	loose.gravity_scale = 39.24 / float(ProjectSettings.get_setting("physics/3d/default_gravity"))
	loose.collision_layer = 4
	loose.collision_mask = 7
	var material := PhysicsMaterial.new()
	material.friction = float(unit.spec.friction)
	material.bounce = 0.2
	loose.physics_material_override = material
	var hull := CollisionShape3D.new()
	hull.shape = source.shape
	hull.transform = source.transform
	loose.add_child(hull)
	var pose: Transform3D = unit.global_transform
	unit.collision_layer = 0
	unit.collision_mask = 0
	source.disabled = true
	unit.add_child(loose)
	loose.top_level = true
	loose.global_transform = pose
	loose.linear_velocity = unit.velocity
	loose.angular_velocity = unit.dynamics.angular_velocity
	car.loose = loose

func _update_released(car: Dictionary, delta: float) -> void:
	if not is_instance_valid(car.loose):
		return
	var unit = car.unit
	var loose: RigidBody3D = car.loose
	unit.global_transform = loose.global_transform
	unit.velocity = loose.linear_velocity
	var visual = unit.get_node("Visual")
	var speed := loose.linear_velocity.dot(-loose.global_basis.z)
	visual.update_parts(delta, speed, 0.0, 0.0, night_lights, false)
	if visual.turret:
		_update_patrol(car, visual, delta)
	if not in_streaming_range(unit.global_position,visible_range+40.0):
		# Rebuild the authored traffic slot when the wreck leaves the streamed region.
		unit.queue_free()
		car.unit = null
		car.loose = null
		car.released = false

func _update_patrol(car: Dictionary, visual, delta: float) -> void:
	var unit = car.unit
	var target = null
	var distance_squared := INF
	var candidates: Array = arena.observer.human_targets() if arena.observer else ([] if player_protected else [player])
	for candidate in candidates:
		var d: float = candidate.global_position.distance_squared_to(unit.global_position)
		if candidate.health>0 and d < distance_squared:
			target = candidate
			distance_squared = d
	var aim: Vector3 = target.global_position + Vector3.UP * 0.65 if target else unit.global_position-unit.global_basis.z
	if pursuit and car.id=="PoliceTraffic" and target and pursuit.opted(pursuit.driver_key(target)) and not pursuit.event_active():
		var seen_firing: bool=arena.observer.human_firing(target) if arena.observer else player.accepts_player_input() and (Input.is_action_pressed("fire_primary") or Input.is_action_pressed("fire_secondary"))
		if distance_squared<3600 and (seen_firing or pursuit.cases.has(pursuit.driver_key(target))):
			pursuit.offer_patrol(car,target)
		visual.traffic_aim(aim,delta,false)
		unit.get_node("Audio").patrol_siren(false)
		return
	if not target:
		car.provoked = false
	elif unit.health < unit.max_health or distance_squared < 9.0:
		car.provoked = true
	elif distance_squared <= 3600.0 and (arena.observer.human_firing(target) if arena.observer else player.accepts_player_input() and (Input.is_action_pressed("fire_primary") or Input.is_action_pressed("fire_secondary"))):
		car.provoked = true
	var firing: bool = is_instance_valid(target) and car.provoked and distance_squared <= 3600.0
	visual.traffic_aim(aim,delta,firing)
	unit.get_node("Audio").patrol_siren(firing)
	car.cooldown = maxf(0.0,float(car.cooldown)-delta)
	if not firing or car.cooldown > 0.0 or not visual.muzzle:
		return
	var armored: bool = car.id == "ArmoredTruck"
	car.cooldown = (4.0 if armored else 8.0) / 32.0
	arena.mounted_shot(unit,visual.muzzle,visual.traffic_fire_direction(),randi_range(2,3 if armored else 4))
	visual.traffic_flash()

func _destroy(car: Dictionary) -> void:
	if car.dead:
		return
	car.dead = true
	if world_sync: world_sync.traffic_destroyed(car.slot)
	if is_instance_valid(car.unit):
		if not world_sync or world_sync.is_master(): _drop_loot(car)
		var proxy: MeshInstance3D = car.unit.get_node("Visual").proxy
		var radius := proxy.get_aabb().size.length()*0.5 if proxy else 3.0
		var blast_id := "ArmoredTruckTraffic" if car.id == "ArmoredTruck" else "DefaultTraffic"
		arena.prop_explosion.call_deferred(car.unit.global_position,self,blast_id,radius)
		preload("res://worlds/wreckage.gd").spawn(self,car.unit.global_position,"car",car.unit)
	if not world_sync or world_sync.is_master(): wrecked.emit(car.id)
	if is_instance_valid(car.unit):
		car.unit.queue_free()


## [M] Traffic Manager rolls conditional drops in priority order. The armored
## truck instead distributes ten CashWorld items around a five-metre circle.
func _drop_loot(car: Dictionary) -> void:
	var armored: bool = car.id == "ArmoredTruck"
	var kind := "Cash"
	if not armored:
		if player.damage_stage() == 2 and randi_range(1, 3) == 2:
			kind = "Repair"
		else:
			for slot: Dictionary in arena.rigs.get(player, []):
				if slot.id != "None" and slot.clips == 0 and randi_range(1, 3) == 2:
					kind = "Ammo"
					break
	var unit: Node3D = car.unit
	var origin := unit.global_position
	var space := get_world_3d().direct_space_state
	for i in (10 if armored else 1):
		var start := origin + Vector3.UP * (1.5 if armored else 0.5)
		if armored:
			start += -unit.global_basis.z.rotated(unit.global_basis.y, TAU * (i + 1) / 10.0) * 5.0
		var query := PhysicsRayQueryParameters3D.create(start, start + Vector3.DOWN * 500.0, 1)
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			continue
		_add_pickup(kind,hit.position)

func _add_pickup(kind: String, ground: Vector3) -> void:
	if world_sync and world_sync.spawn_loot(kind,ground+Vector3.UP*1.5,"traffic"):
		return
	var reward := Sprite3D.new()
	reward.texture = load("res://race/art/%s.png" % kind)
	reward.pixel_size = 2.0 / reward.texture.get_height()
	reward.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	reward.set_meta("kind",kind)
	add_child(reward)
	reward.global_position = ground + Vector3.UP*1.5
	loot.append(reward)

func _collect_loot() -> void:
	if player.has_meta("block_pickups") or player.health<=0: return
	for i in range(loot.size()-1, -1, -1):
		var item := loot[i]
		if item.global_position.distance_squared_to(player.global_position) >= 9.0:
			continue
		var kind := str(item.get_meta("kind"))
		loot.remove_at(i)
		item.queue_free()
		pickup.emit("Traffic" + kind, kind)
