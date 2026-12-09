extends Node3D

## One director per combat arena. Only the firing client submits gameplay damage.
## Each viewer composites all active strikes into one exposure and camera offset.
const Strike := preload("res://race/orbital/strike.gd")
const SupportFlight := preload("res://race/orbital/support_flight.gd")
signal designated(packet: Dictionary)
var feed
var active: Array[Node3D] = []
var flights: Array[Node3D] = []
var last_serial := {}
var exposure: MeshInstance3D
var grade := ShaderMaterial.new()
var camera: Camera3D
var offset := Vector2.ZERO
var weather_world: Node

func _ready() -> void:
	set_physics_process(false)
	set_process(false)
	grade.shader = preload("res://race/orbital/exposure.gdshader")
	visibility_changed.connect(_visibility_changed)

func begin_targeting(car: Node3D, slot: Dictionary) -> void:
	if is_instance_valid(feed): return
	var muzzle: Node3D = slot.assembly.ports[0]
	var start := muzzle.global_position
	var aim := start - car.global_basis.z.normalized()*minf(42.0,float(slot.data.range))
	var hit: Dictionary = get_parent().trace(start,aim,car)
	aim=hit.get("position",aim)
	var ground := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(aim+Vector3.UP*55,aim+Vector3.DOWN*520,1<<17))
	aim=ground.get("position",Vector3(aim.x,car.global_position.y,aim.z))
	feed=preload("res://race/orbital/targeting_feed.gd").new()
	add_child(feed)
	feed.confirmed.connect(func(points):
		feed=null
		if is_instance_valid(car) and car.health>0 and get_parent().rigs.has(car) and get_parent().rigs[car].any(func(s): return is_same(s,slot)):
			slot.rearm=float(slot.data.get("special_cooldown",50.0))
			fire_path(car,slot.data,points))
	feed.dismissed.connect(func(): feed=null)
	feed.begin(get_parent(),car,slot.data,aim)

func cancel_targeting() -> void:
	if is_instance_valid(feed): feed.cancel()

func fire_path(car: Node3D, spec: Dictionary, points: PackedVector3Array) -> void:
	var first := points[0]
	var packet := {"serial":Time.get_ticks_usec(),"p":[first.x,first.y,first.z],"n":[0,1,0],"age":0.0,
		"kind":str(spec.get("designation","Orbital")),"path":points,"color":str(spec.get("color","258bff")),"width":float(spec.get("thickness",1.0)),
		"radius":float(spec.get("visual_radius",32.0))}
	if packet.kind=="Gunship": packet.radio_variant=randi_range(1,2)
	spawn(packet,car,spec)
	designated.emit(packet)

func observations() -> Array:
	var rows := []
	for strike in active + flights:
		if strike.authoritative:
			var row: Dictionary = strike.packet.duplicate()
			row.age = strike.age
			rows.append(row)
	return rows

func receive(sender: String, packet: Dictionary) -> void:
	var serial := int(packet.get("serial",-1))
	var age := float(packet.get("age",0))
	var kind = packet.get("kind","Orbital")
	if kind not in ["Orbital","Gunship","Bomber"]: return
	if serial < 0 or not is_finite(age) or age < 0 or age >= (Strike.END if kind == "Orbital" else 300.0): return
	if kind != "Orbital" and not packet.has("path"): return
	var seen: Dictionary = last_serial.get(sender,{})
	var fall_time := float(packet.get("fall",-1.0))
	if not is_finite(fall_time) or fall_time > age+0.01: return
	var burst = packet.get("burst_at")
	if burst!=null and (not burst is Vector3 or not burst.is_finite() or burst.length_squared()>1e10 or fall_time<0): return
	if seen.has(serial):
		if fall_time >= 0:
			for flight in flights:
				if flight.authority_peer==sender and flight.packet.serial==serial:
					flight.fall(fall_time)
					if burst!=null: flight.break_apart(burst)
		return
	for key in ["p","n"]:
		var a = packet.get(key)
		if not a is Array or a.size() != 3: return
		for n in a:
			if not (n is int or n is float) or not is_finite(float(n)) or absf(n)>100000.0: return
	if packet.has("path"):
		var line = packet.path
		if not line is PackedVector3Array or line.is_empty() or line.size()>96: return
		var length := 0.0
		for i in line.size():
			if not line[i].is_finite() or line[i].abs().length_squared()>1e10: return
			if i>0: length+=line[i].distance_to(line[i-1])
		if length>501.0: return
	for key in ["width","radius"]:
		if packet.has(key) and (not (packet[key] is float or packet[key] is int) or not is_finite(float(packet[key]))): return
	# Keyframes may contain an older aircraft and a newer beam in either order.
	var now := Time.get_ticks_msec()
	for key in seen.keys():
		if now-int(seen[key])>300000: seen.erase(key)
	seen[serial] = now
	last_serial[sender] = seen
	spawn(packet,null,{},sender)

func spawn(packet: Dictionary, shooter: Node3D, spec: Dictionary, sender := "") -> void:
	if packet.get("kind","Orbital") != "Orbital":
		if packet.kind=="Gunship" and float(packet.get("age",0))<0.7:
			GameAudio.sfx("S_WC_GunShip_VO%d"%clampi(int(packet.get("radio_variant",1)),1,2))
		var flight := SupportFlight.new()
		add_child(flight)
		var tuning: Dictionary = spec if shooter else get_parent().weapons[packet.kind]
		flight.authority_peer = sender
		flight.setup(packet,shooter,tuning)
		if packet.has("fall"): flight.fall(float(packet.fall))
		if packet.has("burst_at"): flight.break_apart(packet.burst_at)
		flights.append(flight)
		set_process(true)
		set_physics_process(true)
		return
	var strike := Strike.new()
	var p: Array = packet.p
	var n: Array = packet.n
	add_child(strike)
	strike.global_position = Vector3(p[0],p[1],p[2])
	strike.setup(packet,Vector3(n[0],n[1],n[2]),shooter,spec)
	active.append(strike)
	if not exposure:
		exposure = MeshInstance3D.new()
		var quad:=QuadMesh.new()
		quad.size=Vector2(2,2)
		exposure.mesh=quad
		exposure.layers=1 << 18
		exposure.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		exposure.custom_aabb=AABB(Vector3.ONE*-100000,Vector3.ONE*200000)
		grade.render_priority=90
		exposure.material_override=grade
		add_child(exposure)
		exposure.hide()
	weather_world = get_parent().get_parent().get("world")
	set_physics_process(true)
	set_process(true)

func _physics_process(delta: float) -> void:
	for i in range(flights.size()-1,-1,-1):
		var flight = flights[i]
		flight.advance(delta,get_parent())
		if flight.departed(delta,get_parent()):
			flights.remove_at(i)
			flight.queue_free()
	for i in range(active.size()-1,-1,-1):
		var strike = active[i]
		strike.advance(delta,get_parent())
		if strike.age >= Strike.END:
			active.remove_at(i)
			strike.queue_free()

func _process(_delta: float) -> void:
	var dim := 0.0
	var flash := 0.0
	var ink := 0.0
	var music_gain := 1.0
	var light_energy := 0.0
	var light_origin := Vector3.ZERO
	var light_color := Color.WHITE
	var wind := 0.0
	var shake := Vector2.ZERO
	for strike in active:
		var t: float = strike.age
		var impact: float = t-Strike.CHARGE
		var tail := 1.0-smoothstep(Strike.BEAM,Strike.BEAM+1.1,impact)
		dim = maxf(dim,smoothstep(0,1.18,t)*lerpf(0.97,0.77,smoothstep(0.20,0.70,impact))*tail)
		var energy := (0.9 + 2.9*exp(-maxf(impact,0.0)*4.6))*smoothstep(0.04,0.13,impact)*tail
		if energy > light_energy:
			light_energy = energy
			light_origin = strike.global_position
			light_color = strike.tint
		var shutter := smoothstep(-0.13,-0.075,impact)*(1.0-smoothstep(0.06,0.15,impact))
		ink = maxf(ink,shutter)
		if impact >= 0.075:
			flash = maxf(flash,0.89*exp(-7.5*(impact-0.075)))
		var drop := smoothstep(-0.27,-0.08,impact)*(1.0-smoothstep(0.72,4.20,impact))
		music_gain = minf(music_gain,1.0-drop)
		wind = maxf(wind,smoothstep(0,Strike.CHARGE,t)*tail)
		var power := 0.024*smoothstep(0,Strike.CHARGE,t)
		if impact >= 0.0: power = 0.43*exp(-2.8*impact)+0.075
		var seed_phase: float = float(int(strike.packet.serial)%241)
		shake += Vector2(sin(42*t+seed_phase)+0.32*sin(79*t),cos(57*t+seed_phase)+0.35*sin(83*t)) * power * tail
	GameAudio.set_strike_music_gain(get_instance_id(),music_gain if is_visible_in_tree() else 1.0)
	grade.set_shader_parameter("darkness",dim)
	grade.set_shader_parameter("silhouette",ink)
	grade.set_shader_parameter("whiteout",flash)
	if is_instance_valid(exposure): exposure.visible = is_visible_in_tree() and (dim>0.001 or flash>0.001)
	if is_instance_valid(weather_world):
		weather_world.orbital_weather = wind if is_visible_in_tree() else 0.0
		weather_world.light_orbital_impact(light_origin,light_energy if is_visible_in_tree() else 0.0,light_color)
	unshake()
	camera = get_viewport().get_camera_3d()
	if camera and is_visible_in_tree():
		for flight in flights: shake += flight.camera_shake(camera)
		offset = shake.limit_length(0.55)
		camera.h_offset += offset.x
		camera.v_offset += offset.y
	if active.is_empty() and flights.is_empty():
		set_process(false)
		set_physics_process(false)

func unshake() -> void:
	if is_instance_valid(camera):
		camera.h_offset -= offset.x
		camera.v_offset -= offset.y
	offset = Vector2.ZERO

func _visibility_changed() -> void:
	if not is_visible_in_tree(): clear_presentation()

func _notification(what: int) -> void:
	if what == NOTIFICATION_DISABLED or what == NOTIFICATION_PAUSED:
		clear_presentation()

func _exit_tree() -> void:
	clear_presentation()

func clear_presentation() -> void:
	cancel_targeting()
	if is_instance_valid(GameAudio):
		GameAudio.set_strike_music_gain(get_instance_id(),1.0)
	if is_instance_valid(exposure): exposure.hide()
	unshake()
	if is_instance_valid(weather_world):
		weather_world.orbital_weather = 0.0
		weather_world.light_orbital_impact(Vector3.ZERO,0.0)
