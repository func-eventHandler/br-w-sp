extends Node3D

## Each observer reconstructs the flyby from a single route and clock. Only the
## designating driver submits damage, through the arena's usual multiplayer rules.
const Catalog := preload("res://vehicles/vehicle_catalog.gd")
const AircraftVisual := preload("res://vehicles/vehicle_visual.gd")
const WeaponMount := preload("res://race/weapon_mount.gd")
const Voice := preload("res://race/spatial_voice.gd")
const FIRE := preload("res://race/orbital/GunshipFire.ogg")
const RELEASE := preload("res://race/orbital/GunshipRelease.ogg")
const LEAD_IN := 2.8
const ROUND_INTERVAL := 60.0 / 2000.0
const TRACER_TIME := 0.045
const TRACER_WIDTH := 4.0
const BOMB_FALL := 0.82

var packet: Dictionary
var authoritative := false
var attacker: WeakRef
var spec: Dictionary
var age := 0.0
var bomber := false
var route := Curve3D.new()
var length_m := 0.0
var run_time := 0.0
var first := Vector3.ZERO
var last := Vector3.ZERO
var heading := Vector3.FORWARD
var flank := Vector3.RIGHT
var route_ceiling := -INF
var aircraft := AircraftVisual.new()
var gun: WeaponMount
var fire_voice := Voice.new()
var engine_voice := Voice.new()
var released := false
var next_round := 0
var next_bomb := 0
var bomb_count := 0
var bombs: Array[Dictionary] = []
var shake_at := Vector3.ZERO
var shake_age := 99.0
var departure_check := 0.0
var hull := Area3D.new()
const MAX_HEALTH := 48.0
const Crash := preload("res://race/orbital/aircraft_crash.gd")
const FALLING_HEALTH_FRACTION := Crash.FALLING_HEALTH_FRACTION
var health := MAX_HEALTH
var crash := Crash.new()
var crash_time := -1.0
var impacted := false
var authority_peer := ""
var crash_basis := Basis.IDENTITY

func setup(data: Dictionary, shooter: Node3D, tuning: Dictionary) -> void:
	packet = data
	age = float(data.age)
	authoritative = shooter != null
	if shooter: attacker = weakref(shooter)
	spec = tuning.duplicate()
	bomber = data.kind == "Bomber"
	for point: Vector3 in data.path:
		route.add_point(point)
		route_ceiling = maxf(route_ceiling,point.y)
	length_m = route.get_baked_length()
	first = route.get_point_position(0)
	last = route.get_point_position(route.point_count - 1)
	var across := (last - first).slide(Vector3.UP)
	if across.length_squared() < 1.0:
		for point: Vector3 in data.path:
			var v := (point - first).slide(Vector3.UP)
			if v.length_squared() > across.length_squared(): across = v
	if across.length_squared() > 0.001: heading = across.normalized()
	flank = heading.cross(Vector3.UP)
	run_time = clampf(length_m / (48.0 if bomber else 24.0), 1.4, 9.0)
	bomb_count = clampi(ceili(length_m / 13.0) + 1, 2, 32)
	var model := Catalog.resolve("Spitfire" if bomber else "Apache")
	model.textures.skin1 = "support_spitfire.png" if bomber else "support_apache.png"
	add_child(aircraft)
	aircraft.assemble(model, 1)
	aircraft.scale = Vector3.ONE * 1.5
	aircraft.add_child(hull)
	hull.monitoring = false
	hull.collision_mask = 0
	hull.collision_layer = 1 << 20
	hull.set_meta("support_flight",self)
	var bounds := AABB(Vector3(-2,-1,-4),Vector3(4,2,8))
	if aircraft.proxy:
		bounds = aircraft.global_transform.affine_inverse()*aircraft.proxy.global_transform*aircraft.proxy.get_aabb()
	var shape := BoxShape3D.new()
	shape.size = bounds.size.max(Vector3.ONE)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	hull.position = bounds.get_center()
	hull.add_child(collider)
	aircraft.shadow.hide()
	aircraft.shadow.set_physics_process(false)
	if not bomber:
		var arena = get_parent().get_parent()
		gun = WeaponMount.new()
		gun.setup(arena, aircraft, "Apache", "primary", "MiniGun")
		# At 2,000 RPM the next round can fire before the previous tracer fades.
		var second: MeshInstance3D = arena.model("Bullet")
		gun.add_child(second)
		second.top_level = true
		second.hide()
		gun.tracers.append(second)
	move_aircraft()
	aircraft.reset_physics_interpolation()
	add_child(engine_voice)
	var engine := preload("res://vehicles/audio/SpitfireEngine_SFX.ogg") if bomber else preload("res://vehicles/audio/ApacheEngine_SFX.ogg")
	engine_voice.start(engine,aircraft.global_position,-12,32,520,aircraft,fmod(age,engine.get_length()))
	add_child(fire_voice)
	# A late keyframe may arrive mid-pass. Resume the loop at its playback phase
	# and reconstruct only bombs still airborne, without replaying earlier hits.
	var elapsed := maxf(0.0, age - LEAD_IN)
	next_round = ceili(elapsed / ROUND_INTERVAL)
	released = elapsed >= run_time
	if bomber:
		while next_bomb < bomb_count and bomb_time(next_bomb) < age:
			if bomb_time(next_bomb) <= float(packet.get("fall",INF)) and age < bomb_time(next_bomb) + BOMB_FALL:
				drop_bomb(next_bomb)
			next_bomb += 1

func target(fraction: float) -> Vector3:
	return route.sample_baked(clampf(fraction,0.0,1.0) * length_m)

func station(t: float) -> Vector3:
	# A straight flight line lets both craft traverse hairpins and closed strokes
	# without turning on the spot. The weapons cover the penned route beneath it.
	var along := maxf(36.0, (last-first).slide(Vector3.UP).length())
	var center := (first+last)*0.5
	center.y = route_ceiling
	var start := center - heading * along * 0.5
	var finish := center + heading * along * 0.5
	var altitude := 46.0 if bomber else 40.0
	var offset := Vector3.UP * altitude if bomber else flank*32.0 + Vector3.UP*altitude
	var travel := heading*along/run_time
	if t < LEAD_IN:
		var s := LEAD_IN-t
		return start+offset - travel*s - heading*s*s*43.0 + Vector3.UP*s*s*(32.0 if bomber else 11.0)
	if t <= LEAD_IN + run_time:
		var u := (t-LEAD_IN)/run_time
		return start.lerp(finish,u) + offset + Vector3.UP*(sin(PI*u)*(-8.0 if bomber else 1.5))
	var out := t-LEAD_IN-run_time
	# Ease into the climb and accelerate out to the visual horizon.
	var ramp := out - (1.0-exp(-out))
	return finish+offset+travel*out+(heading*(152.0 if bomber else 95.0)+Vector3.UP*(100.0 if bomber else 55.0))*ramp

func move_aircraft() -> void:
	var pos := station(age)
	var nose := station(age+0.025)-pos
	if not bomber:
		var broadside := target((age-LEAD_IN)/run_time)-pos
		var blend := smoothstep(LEAD_IN-1.2,LEAD_IN,age)*(1.0-smoothstep(0.0,1.6,age-LEAD_IN-run_time))
		broadside.y *= 0.18
		nose = nose.normalized().lerp(broadside.normalized(),blend)
	aircraft.global_position = pos
	if nose.length_squared() > 0.000001: aircraft.look_at(pos+nose,Vector3.UP)

func fire_round(arena, index: int) -> void:
	var aim := target(index*ROUND_INTERVAL/run_time)
	# Deterministic spread keeps an observer's stream on the same patches of road.
	var phase := float(int(packet.serial)%997) + index*2.39996
	aim += Vector3(cos(phase),0,sin(phase))* (0.35+0.7*absf(sin(index*3.31)))
	var owner_car: Node3D = attacker.get_ref() if attacker else null
	shake_at = gunship_round(arena,gun,owner_car,hull,aim,index,spec,authoritative,1.5)
	shake_age = 0.0

## The pursuit Apache uses the same ammunition and tracer as a designated gunship pass.
static func gunship_round(arena, mount, source: Node3D, exclude: CollisionObject3D, aim: Vector3, index: int, tuning: Dictionary, apply_damage: bool, model_scale: float) -> Vector3:
	var muzzle: Node3D = mount.ports[0]
	var origin := muzzle.global_position
	var direction := origin.direction_to(aim)
	if direction.is_zero_approx(): return origin
	var hit: Dictionary = arena.trace(origin,aim+direction*2.0,source,exclude)
	var impact: Vector3 = hit.get("position",aim)
	if apply_damage and is_instance_valid(source) and not hit.is_empty():
		arena.impact_splash(hit,float(tuning.damage),source,float(tuning.get("impact_radius",7.5)))
	arena.particles.spark(impact)
	var up := Vector3.RIGHT if absf(direction.y)>0.99 else Vector3.UP
	var bore := Basis.looking_at(direction,up)
	muzzle.global_basis = bore.scaled(Vector3.ONE*model_scale)
	mount.flash(0,ROUND_INTERVAL)
	var tracer: MeshInstance3D = mount.tracers[index % mount.tracers.size()]
	WeaponMount.draw_tracer(tracer,Transform3D(bore,origin),origin.distance_to(impact),TRACER_TIME,false,TRACER_WIDTH)
	tracer.reset_physics_interpolation()
	return impact

func bomb_time(index: int) -> float:
	return LEAD_IN + run_time * float(index) / (bomb_count-1)

func drop_bomb(index: int) -> void:
	var start_time := bomb_time(index)
	var start := station(start_time) + Vector3.DOWN * 1.5
	var aim := target(float(index)/(bomb_count-1))
	var model: MeshInstance3D = get_parent().get_parent().model("Shell")
	add_child(model)
	model.scale = Vector3(1.8,1.8,2.1)
	var bomb := {"time":start_time,"from":start,"to":aim,"mesh":model}
	model.global_position = bomb_position(bomb,clampf((age-start_time)/BOMB_FALL,0,1))
	model.reset_physics_interpolation()
	bombs.append(bomb)

func bomb_position(bomb: Dictionary, u: float) -> Vector3:
	var a: Vector3 = bomb.from
	var b: Vector3 = bomb.to
	var p := a.lerp(b,u)
	p.y = lerpf(a.y,b.y,u*u)
	return p

func step_bombs(arena) -> void:
	while crash_time < 0 and next_bomb < bomb_count and age >= bomb_time(next_bomb):
		drop_bomb(next_bomb)
		next_bomb += 1
	for i in range(bombs.size()-1,-1,-1):
		var bomb := bombs[i]
		var u := clampf((age-float(bomb.time))/BOMB_FALL,0.0,1.0)
		var model: MeshInstance3D = bomb.mesh
		var from := model.global_position
		var to := bomb_position(bomb,u)
		var owner_car: Node3D = attacker.get_ref() if attacker else null
		var hit: Dictionary = arena.trace(from,to,owner_car,hull) if from.distance_squared_to(to)>0.0001 else {}
		model.global_position = to
		var ahead := bomb_position(bomb,u+0.01)
		if to.distance_squared_to(ahead)>0.000001:
			model.look_at(ahead,Vector3.RIGHT if absf(to.direction_to(ahead).y)>0.99 else Vector3.UP)
		if u < 1.0 and hit.is_empty(): continue
		var impact: Vector3 = hit.get("position",to)
		if authoritative and owner_car:
			arena.explode(impact,spec,owner_car,"ExplosionLarge_SFX")
		else:
			arena.show_explosion(impact,float(spec.outer_radius),"ExplosionLarge_SFX")
		shake_at = impact
		shake_age = 0.0
		model.queue_free()
		bombs.remove_at(i)

func advance(delta: float, arena) -> void:
	age += delta
	shake_age += delta
	if crash_time >= 0:
		crash_step(arena)
		if bomber: step_bombs(arena)
		return
	move_aircraft()
	aircraft.update_parts(delta,0.0,0.0,0.0,false,false)
	if bomber:
		step_bombs(arena)
		return
	var elapsed := age-LEAD_IN
	if elapsed >= 0 and elapsed < run_time and not fire_voice.playing:
		fire_voice.start(FIRE,aircraft.global_position,-3,36,600,aircraft,fmod(elapsed,FIRE.get_length()))
	while next_round*ROUND_INTERVAL <= elapsed and next_round*ROUND_INTERVAL < run_time:
		fire_round(arena,next_round)
		next_round += 1
	if elapsed >= run_time and not released:
		released = true
		fire_voice.stop()
		fire_voice.start(RELEASE,aircraft.global_position,-3,36,600,aircraft)

func camera_shake(camera: Camera3D) -> Vector2:
	var duration := 0.52 if bomber else 0.10
	if not camera or shake_age >= duration: return Vector2.ZERO
	var falloff := 1.0-smoothstep(4.0,110.0 if bomber else 65.0,camera.global_position.distance_to(shake_at))
	var pulse := falloff*(1.0-shake_age/duration)*(0.32 if bomber else 0.085)
	return Vector2(sin(76.0*age),cos(61.0*age))*pulse

func hit(amount: float, source: Node) -> void:
	if impacted or amount <= 0 or not is_finite(amount): return
	if not authoritative:
		var observer = get_parent().get_parent().observer
		if observer and source == observer.local_car():
			observer.online.broadcast_world("support_hit",{"serial":packet.serial,"amount":amount},true,authority_peer)
		return
	health -= amount
	if health <= 0:
		if crash_time<0: fall(age)
		else: break_apart(aircraft.global_position)
		get_parent().designated.emit(packet.merged({"age":age},true))

func fall(at: float) -> void:
	if crash_time >= 0: return
	crash_time = at
	packet["fall"] = at
	var now := age
	age = at
	move_aircraft()
	crash_basis = aircraft.global_basis.orthonormalized()
	age = now
	health=MAX_HEALTH*FALLING_HEALTH_FRACTION
	crash.start_smoke(aircraft,get_parent().get_parent(),bomber)
	fire_voice.stop()
	engine_voice.stop()

func crash_step(arena) -> void:
	if impacted: return
	var t := maxf(0,age-crash_time)
	var origin := station(crash_time)
	var drift := (station(crash_time+0.05)-origin)/0.05
	var pose := Crash.pose_at(Transform3D(crash_basis,origin),drift,t,bomber)
	var next := pose.origin
	var hit_ground := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(aircraft.global_position+Vector3.UP*0.1,next+Vector3.DOWN,1<<17))
	aircraft.global_position = next
	aircraft.global_basis = pose.basis.scaled(Vector3.ONE*1.5)
	aircraft.update_parts(1.0/Engine.physics_ticks_per_second,0,0,0,false,false)
	crash.move_smoke(aircraft,bomber)
	if not hit_ground.is_empty(): break_apart(hit_ground.position)
	elif t>20.0:
		impacted=true
		crash.end_smoke()

func break_apart(at: Vector3) -> void:
	if impacted or not at.is_finite(): return
	impacted=true
	packet["burst_at"]=at
	hull.set_deferred("collision_layer",0)
	var arena=get_parent().get_parent()
	crash.end_smoke()
	aircraft.hide()
	shake_at=at
	shake_age=0
	var source=attacker.get_ref() if attacker else null
	Crash.burst(arena,at,flank,heading,(source if is_instance_valid(source) else arena) if authoritative else null,hull)

func _exit_tree() -> void:
	crash.end_smoke()

func departed(delta: float, arena) -> bool:
	if crash_time >= 0: return impacted and bombs.is_empty()
	if age < LEAD_IN + run_time + 4.0: return false
	departure_check -= delta
	if departure_check > 0.0: return false
	departure_check = 0.4
	var position_3d := aircraft.global_position
	for driver in arena.rigs:
		if is_instance_valid(driver) and driver.global_position.distance_squared_to(position_3d) < 2200.0*2200.0:
			return false
	var camera := get_viewport().get_camera_3d()
	if not camera: return true
	# Keep the tips of the rotor and wings alive as they cross the frustum edge.
	for plane in camera.get_frustum():
		if plane.distance_to(position_3d) > 18.0: return true
	return false
