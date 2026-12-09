extends Node3D

const Rules := preload("res://roam/pursuit/dispatch.json")
const Response := preload("res://roam/pursuit/unit.gd")
const Wreck := preload("res://worlds/wreckage.gd")
const MAX_UNITS := 32
const Visibility := preload("res://roam/pursuit/spawn_visibility.gd")
const Layout := preload("res://roam/pursuit/roadblock_layout.gd")
var rng := RandomNumberGenerator.new()
var roads := preload("res://roam/pursuit/roads.gd").new()
var game
var net
var authority := ""
var cases := {}
var units := {}
var serial := 0
var network_wait := 0.0
var dispatch_wait := 0.0
var reported := {}
var net_heat := 0
var net_level := 0
var barricades := preload("res://roam/pursuit/barricades.gd").new()
var net_search := false
var pending_damage := {}
var remote_sequence := -1
var sequence := 0

func bind(hub, region: String) -> void:
	game=hub
	net=hub.traffic.world_sync
	barricades.bind(hub)
	hub.traffic.pursuit=self
	hub.arena.pursuit=self
	roads.build(region)
	hub.arena.prop_destroyed.connect(_prop_destroyed)
	hub.arena.vehicle_destroyed_by.connect(_vehicle_destroyed)
	hub.arena.weapon_observed.connect(_shot)
	if net: Online.world_packet.connect(receive)

func master() -> bool:
	return not net or net.is_master()

func local_key() -> String:
	return Online.local_id if net else "local"

func driver(key: String):
	return game.car if key==local_key() else game.observer.remote.get(key) if game.observer else null

func opted(key: String) -> bool:
	if key==local_key(): return Campaign.cheat("wanted_pursuits",true)
	return game.observer and game.observer.frames.get(key,{}).get("pursuits",false)

func local_heat() -> int:
	if not opted(local_key()) or event_active(): return 0
	var confirmed: int=int(cases.get(local_key(),{}).get("heat",0)) if master() else net_heat
	return maxi(confirmed,game.arrival_heat)

func wanted_now() -> bool:
	return local_heat()>0

func switching_vehicle(key: String) -> bool:
	var car=driver(key)
	if not is_instance_valid(car) or car.health<=0 or not car.visible or not opted(key) or event_active(): return false
	if key==local_key(): return game.switching_vehicle and not game.suspended
	var state: Dictionary=game.observer.frames.get(key,{})
	return state.get("switching_vehicle",false) and not state.get("stale",false) and not state.get("wreck",false)

func accept_harbor_heat(key: String, amount: int) -> void:
	if not eligible(key): return
	var extra:=clampi(amount,0,int(Rules.data.thresholds.back()))-int(cases.get(key,{}).get("heat",0))
	if extra>0: credit(driver(key),extra)

func event_active() -> bool:
	return game.minigames and not game.minigames.state.is_empty()

func eligible(key: String) -> bool:
	var car=driver(key)
	if not is_instance_valid(car) or not opted(key) or car.health<=0 or not car.visible or event_active(): return false
	if key==local_key(): return not (game.suspended or game.browsing or car.menu_protected)
	var state: Dictionary=game.observer.frames.get(key,{})
	return not state.get("protected",true) and not state.get("wreck",false) and not state.get("stale",false)

func driver_key(attacker) -> String:
	if not is_instance_valid(attacker): return ""
	if attacker==game.car: return local_key()
	return str(attacker.get_meta("remote_peer",""))

func level(heat: int) -> int:
	var result:=0
	for boundary in Rules.data.thresholds:
		if heat>=boundary: result+=1
	return result

func credit(attacker, points: int) -> void:
	if not master(): return
	var key:=driver_key(attacker)
	if key=="" or not eligible(key): return
	if not cases.has(key):
		cases[key]={"heat":0,"last":attacker.global_position,"hidden":0.0,"delay":0.0,"retired":{},"block_wait":rng.randf_range(1.0,3.0)}
	var chase: Dictionary=cases[key]
	chase.heat=mini(int(Rules.data.thresholds.back()),int(chase.heat)+points)
	chase.last=attacker.global_position
	chase.hidden=0.0

func _prop_destroyed(kind: String, _position: Vector3, attacker) -> void:
	var stats: Dictionary=game.arena.destructibles.get(kind,{})
	credit(attacker,8 if kind.to_lower().begins_with("landmark") else 3 if stats.get("explosive",false) else 1)

func _vehicle_destroyed(vehicle, attacker) -> void:
	if vehicle.has_meta("pursuit_id"): credit(attacker,6)
	elif vehicle.has_meta("traffic_slot"): credit(attacker,4)

## A police traffic slot hands off its pose and health to a drivable cruiser.
## Its lane stays reserved until the pursuit finishes or that cruiser is wrecked.
func ambient_contact(car: Dictionary, source: Node) -> bool:
	if car.id!="PoliceTraffic" or event_active() or not master(): return false
	if car.get("dispatched",false): return true
	var unit=car.unit
	var target=unit.get_meta("pursuit_attacker") if unit.has_meta("pursuit_attacker") else source if source else unit.contact_source
	if is_instance_valid(target) and driver_key(target)!="": return offer_patrol(car,target,true)
	return Campaign.cheat("wanted_pursuits",true)

func offer_patrol(car: Dictionary, target, struck := false) -> bool:
	if car.id!="PoliceTraffic" or event_active(): return false
	var key:=driver_key(target)
	if key=="" or not eligible(key): return false
	if not master(): return true
	if car.get("dispatched",false) or not is_instance_valid(car.unit): return true
	if car.unit.health<=0: return true
	if not cases.has(key): credit(target,1)
	var limit: int=Rules.data.teams[level(cases[key].heat)-1].size()
	if active_count(key)>=limit or units.size()>=MAX_UNITS:
		if not struck: return true
		var farthest=null
		var far_distance:=0.0
		for unit in units.values():
			if unit.suspect!=key or unit.role!="cruiser": continue
			var distance: float=unit.body.global_position.distance_squared_to(target.global_position)
			if distance>far_distance:
				far_distance=distance
				farthest=unit
		if farthest: remove_unit(farthest.id)
		elif units.size()>=MAX_UNITS or active_count(key)>limit: return true
	car.dispatched=true
	# Damage and contact callbacks may run during a Jolt query. Swap bodies after it.
	adopt.call_deferred(car,key)
	return true

func adopt(car: Dictionary, key: String) -> void:
	if not master() or not cases.has(key) or not eligible(key) or not is_instance_valid(car.unit) or car.dead:
		car.dispatched=false
		return
	var old=car.unit
	var pose: Transform3D=old.global_transform
	var hp: float=old.health/old.max_health
	var speed: Vector3=old.velocity
	old.hide()
	old.queue_free()
	car.unit=null
	var unit=spawn_unit("cruiser",key,pose)
	unit.traffic_slot=int(car.slot)
	unit.body.health=unit.body.max_health*hp
	unit.body.velocity=speed

func car_for_traffic_slot(slot: int):
	for unit in units.values():
		if unit.traffic_slot==slot: return unit.body
	return null

func active_count(key: String) -> int:
	var count:=0
	for unit in units.values():
		if unit.suspect==key and not unit.parked: count+=1
	return count

func spawn_unit(role: String, key: String, pose: Transform3D, replica_id: int=-1):
	var unit:=Response.new()
	var id:=replica_id
	if id<0:
		serial+=1
		id=serial
	var profile: String=Rules.data.units[role].get("profile",role)
	unit.setup(self,id,role,key,Rules.data.units[profile],pose,replica_id>=0)
	units[id]=unit
	if replica_id<0:
		unit.body.destroyed.connect(unit_down.bind(id),CONNECT_ONE_SHOT)
		unit.body.wrecked_in_collision.connect(credit.bind(6))
	return unit

func retire_slot(unit, destroyed: bool) -> void:
	if unit.traffic_slot<0: return
	var car: Dictionary=game.traffic.fleet[unit.traffic_slot]
	car.dispatched=false
	car.provoked=false
	if destroyed:
		car.dead=true
		game.traffic._drop_loot({"id":car.id,"unit":unit.body})
		if net: net.traffic_destroyed(unit.traffic_slot)
		game.traffic.wrecked.emit(car.id)

func unit_down(id: int) -> void:
	var unit=units.get(id)
	if not unit: return
	if unit.aircraft: unit.start_fall()
	else: remove_unit(id,true)

func remove_unit(id: int, destroyed:=false) -> void:
	if not units.has(id): return
	var unit=units[id]
	units.erase(id)
	unit.crash.end_smoke()
	retire_slot(unit,destroyed)
	if is_instance_valid(unit.body):
		var pos: Vector3=unit.body.global_position
		if destroyed:
			if unit.aircraft: unit.Crash.burst(game.arena,pos,unit.body.global_basis.x,-unit.body.global_basis.z,game.arena if master() else null,unit.body)
			else: game.arena.show_explosion(pos,5.0)
			Wreck.spawn(game.arena,pos,"car",unit.body)
			if master() and net: Online.broadcast_world("pursuit_wreck",{"id":id,"pos":pos,"air":unit.aircraft})
			if cases.has(unit.suspect):
				cases[unit.suspect].retired[unit.role]=275.0 if unit.role=="spotter" else (60.0 if unit.aircraft else 12.0)
		unit.body.hide()
		unit.body.queue_free()

func clear_case(key: String) -> void:
	cases.erase(key)
	for id in units.keys():
		if units[id].suspect==key and units[id].fall_time<0: remove_unit(id)

func _physics_process(delta: float) -> void:
	if net and authority!=net.master:
		authority=net.master
		for id in units.keys(): remove_unit(id)
		barricades.clear()
		cases.clear()
		reported.clear()
		pending_damage.clear()
		net_level=0
		net_heat=0
		remote_sequence=-1
	var my_key:=local_key()
	if game.arrival_heat>0 and (not opted(my_key) or game.car.health<=0 or event_active()): game.arrival_heat=0
	if master():
		if game.arrival_heat>0 and eligible(my_key) and (not net or Online.world_ready):
			accept_harbor_heat(my_key,game.arrival_heat)
			game.arrival_heat=0
		dispatch_wait-=delta
		for key: String in cases.keys():
			if not eligible(key):
				if switching_vehicle(key): continue
				clear_case(key)
				continue
			var chase: Dictionary=cases[key]
			chase.hidden+=delta
			chase.delay-=delta
			chase.block_wait=float(chase.get("block_wait",0.0))-delta
			for kind in chase.retired.keys():
				chase.retired[kind]-=delta
				if chase.retired[kind]<=0: chase.retired.erase(kind)
			if chase.hidden>float(Rules.data.search_seconds):
				clear_case(key)
				continue
			if dispatch_wait<=0 and (chase.delay<=0 or chase.block_wait<=0):
				dispatch(key,chase)
		for id in units.keys():
			var unit=units[id]
			if unit.fall_time>=0:
				if unit.falling_step(delta): remove_unit(id,true)
				continue
			var target=driver(unit.suspect)
			if not is_instance_valid(target) or not cases.has(unit.suspect): continue
			unit.advance(delta,target,cases[unit.suspect])
			var dist: float=unit.body.global_position.distance_to(target.global_position)
			if not unit.aircraft and (unit.body.position.y<target.position.y-95 or dist>(550 if unit.parked else 350) or
				(unit.parked and unit.age>10 and dist>90 and target.velocity.dot(unit.body.global_position-target.global_position)<0)):
				remove_unit(id)
		barricades.advance(self,delta)
		if dispatch_wait<=0: dispatch_wait=0.45
		net_level=level(cases.get(my_key,{}).get("heat",0))
		net_search=cases.get(my_key,{}).get("hidden",0)>3
	else:
		for unit in units.values(): unit.present_replica(delta)
	network_wait-=delta
	if net and network_wait<=0:
		network_wait=0.16
		if master(): publish()
		elif authority!="":
			if game.arrival_heat>0 and Online.world_ready:
				Online.broadcast_world("pursuit_arrive",{"heat":game.arrival_heat},true,authority)
			if not pending_damage.is_empty():
				Online.broadcast_world("pursuit_hit",{"hits":pending_damage.duplicate()},true,authority)
				pending_damage.clear()
	var display:=level(local_heat()) if Online.hud_mode!="off" else 0
	game.hud.stars.display(display,net_search)

func approach_pose(origin: Vector3, heading: Vector3, distance: float) -> Transform3D:
	if roads.near_road(origin): return roads.along(origin,heading,distance)
	# Search side streets and unmarked yards for a connected patch of pavement.
	# Stepping the ray along the approach rejects rooftops and cliffs.
	var space:=get_world_3d().direct_space_state
	heading=heading.slide(Vector3.UP).normalized()
	if heading.is_zero_approx(): heading=Vector3.FORWARD
	var best:=Transform3D(Basis.looking_at(heading),origin)
	var best_distance:=0.0
	for angle in [0.0,0.42,-0.42,0.85,-0.85,1.55,-1.55,PI]:
		var bearing:=heading.rotated(Vector3.UP,angle)
		var ground:=origin
		for i in 12:
			var ahead:=ground+bearing*distance/12.0
			var obstruction:=PhysicsRayQueryParameters3D.create(ground+Vector3.UP*1.6,ahead+Vector3.UP*1.6,1)
			if not space.intersect_ray(obstruction).is_empty(): break
			var probe:=PhysicsRayQueryParameters3D.create(ahead+Vector3.UP*4,ahead+Vector3.DOWN*7,1)
			var hit:=space.intersect_ray(probe)
			if hit.is_empty() or hit.normal.y<0.7: break
			ground=hit.position
			var covered:=origin.distance_to(ground)
			if covered>best_distance:
				best_distance=covered
				best=Transform3D(Basis.looking_at(bearing),ground)
			if i==11: return best
	return best if best_distance>=20 else roads.along(origin,heading,distance)

# The room authority allocates a single air unit. Keep its suspect on equal
# wanted levels, and hand the slot to a five-star chase when one starts.
func air_assignment() -> String:
	var incumbent := ""
	for unit in units.values():
		if unit.aircraft:
			if unit.fall_time>=0: return ""
			incumbent=unit.suspect
			break
	var best := ""
	var highest := 3
	for key: String in cases:
		var stars:=level(cases[key].heat)
		if stars>highest or (stars>=4 and stars==highest and key==incumbent):
			highest=stars
			best=key
	return best

func dispatch(key: String, chase: Dictionary) -> void:
	var target=driver(key)
	var stars:=level(chase.heat)
	var views:=Visibility.collect(game)
	var heading: Vector3=target.velocity.slide(Vector3.UP)
	heading=heading.normalized() if heading.length_squared()>16 else (-target.global_basis.z).slide(Vector3.UP).normalized()
	if heading.is_zero_approx(): heading=Vector3.FORWARD
	if stars>=2 and chase.get("block_wait",0.0)<=0:
		dispatch_roadblock(key,chase,stars,heading,views)
	if chase.delay>0: return
	var wanted: Array=Rules.data.teams[stars-1].duplicate()
	var assigned:=air_assignment() if stars>=4 else ""
	if assigned!=key:
		wanted.erase("gunship")
		wanted.erase("spotter")
	for unit in units.values():
		if unit.suspect==key: wanted.erase(unit.role)
	# Try other missing units when a forward intercept would be visible.
	for kind: String in wanted:
		if chase.retired.has(kind): continue
		var candidate=reinforcement_pose(kind,chase.last,target,heading,views)
		if candidate==null: continue
		var replace=[]
		if kind in ["gunship","spotter"]:
			for unit in units.values():
				if unit.aircraft: replace.append(unit.id)
		if active_count(key)>=Rules.data.teams[stars-1].size():
			var needed: Array=Rules.data.teams[stars-1].duplicate()
			for unit in units.values():
				if unit.suspect!=key or unit.parked or unit.fall_time>=0: continue
				if unit.role in needed: needed.erase(unit.role)
				else:
					if unit.id not in replace: replace.append(unit.id)
					break
		if units.size()-replace.size()>=MAX_UNITS: break
		for id in replace: remove_unit(id)
		spawn_unit(kind,key,candidate)
		chase.delay=rng.randf_range(1.2,2.1)
		return
	chase.delay=0.9

func reinforcement_pose(kind: String, origin: Vector3, target, heading: Vector3, views: Array):
	var space:=get_world_3d().direct_space_state
	var air:=kind in ["gunship","spotter"]
	var front:=kind=="rhino"
	var radius:=10.0 if air else 5.5
	var base:=clampf(target.velocity.length()*2.0+78.0,95.0,165.0) if front else rng.randf_range(49.0,72.0)
	for i in 5:
		var pose: Transform3D
		if air:
			var bearing:=heading.rotated(Vector3.UP,[0.0,1.3,-1.3,2.65,-2.65][i])
			var station: Vector3=target.global_position-bearing*(base+i*9.0)+Vector3.UP*(40.0+i*3)
			var roof:=space.intersect_ray(PhysicsRayQueryParameters3D.create(station+Vector3.UP*100,station,1<<17))
			if not roof.is_empty(): station.y=roof.position.y+13
			pose=Transform3D(Basis.looking_at(bearing),station)
		else:
			var approach:=heading if front else -heading
			var distance:=base+i*32.0
			pose=approach_pose(origin,approach,distance) if i==0 else roads.along(origin,approach,distance)
			pose.basis=pose.basis.rotated(Vector3.UP,PI)
			pose.origin+=pose.basis.x*(1.9 if serial%2 else -1.9)+Vector3.UP*0.35
		if pose.origin.distance_squared_to(target.global_position)<28.0*28.0: continue
		if Visibility.hidden(space,views,pose.origin+Vector3.UP*1.5,radius,game.world.draw_distance): return pose
	return null

func dispatch_roadblock(key: String, chase: Dictionary, stars: int, heading: Vector3, views: Array) -> void:
	chase.block_wait=rng.randf_range(1.0,2.5)
	var origin: Vector3=chase.last
	if chase.has("block_at"):
		var offset: Vector3=chase.block_at-origin
		if offset.length()<95.0 or (offset.dot(heading)>0 and offset.length()<500): return
		chase.erase("block_at")
	if not chase.has("formation") or chase.get("heavy_block",false)!=(stars>=4):
		chase.formation=Layout.roll(stars,rng)
		chase.heavy_block=stars>=4
	var car_count:=0
	for slot in chase.formation:
		if slot[0] in ["blocker","swat_blocker"]: car_count+=1
	if units.size()+car_count>MAX_UNITS or barricades.entries.size()+chase.formation.size()-car_count>barricades.LIMIT: return
	var space:=get_world_3d().direct_space_state
	var start:=clampf(driver(key).velocity.length()*2.7+rng.randf_range(73,110),90,190)
	for step in [0,45,95,160,230,295]:
		var road:=roads.along(origin,heading,start+float(step))
		if road.origin.distance_to(origin)<55 or (road.origin-origin).dot(heading)<15: continue
		if not Visibility.hidden(space,views,road.origin+Vector3.UP*1.5,12,game.world.draw_distance): continue
		var crowded:=false
		for unit in units.values():
			if unit.parked and unit.body.global_position.distance_squared_to(road.origin)<26.0*26.0:
				crowded=true
				break
		if crowded: continue
		var placements:=Layout.place(chase.formation,road,space)
		if placements.is_empty(): continue
		var exposed:=false
		for member in placements:
			if not Visibility.hidden(space,views,member[1].origin+Vector3.UP*1.5,4.0,game.world.draw_distance):
				exposed=true
				break
		if exposed: continue
		for member in placements:
			if member[0] in ["blocker","swat_blocker"]: spawn_unit(member[0],key,member[1])
			else: barricades.deploy(key,member[0],member[1])
		chase.block_at=road.origin
		chase.erase("formation")
		chase.block_wait=rng.randf_range(6.0,12.0)
		return

func intercept_hit(body, amount: float, attacker) -> bool:
	if is_instance_valid(attacker) and (attacker.has_meta("pursuit_id") or attacker.has_meta("pursuit_turret")): return true
	var id: int=body.get_meta("pursuit_id")
	if master():
		var unit=units.get(id)
		if unit and unit.fall_time>=0 and amount>0 and is_finite(amount):
			unit.wreck_health-=amount
			if unit.wreck_health<=0: remove_unit(id,true)
			return true
		return false
	if attacker==game.car and amount>0 and is_finite(amount):
		pending_damage[str(id)]=minf(10000,pending_damage.get(str(id),0.0)+amount)
	return true

func _shot(car, weapon: String, _port: int, origin: Vector3, direction: Vector3, _distance: float) -> void:
	if not net or not master() or car.has_meta("practice_unit") or not car.has_meta("pursuit_id") or weapon not in ["GrenadeLauncher","MainGun","Laser"]: return
	Online.broadcast_world("pursuit_shot",{"id":car.get_meta("pursuit_id"),"p":origin,"d":direction,"length":_distance,"weapon":weapon},weapon!="Laser")

func publish() -> void:
	sequence+=1
	for key: String in game.observer.remote:
		var peer=driver(key)
		if not is_instance_valid(peer): continue
		var view: Array=game.observer.frames.get(key,{}).get("pursuit_view",[])
		var eye: Vector3=peer.global_position if view.is_empty() else view[0]
		var radius_sq:=pow(game.world.draw_distance+50.0,2)
		var rows: Array=[]
		for unit in units.values():
			var at: Vector3=unit.body.global_position
			if unit.suspect!=key and minf(peer.global_position.distance_squared_to(at),eye.distance_squared_to(at))>radius_sq: continue
			rows.append([unit.id,unit.role,unit.suspect,unit.body.global_transform,unit.body.velocity,unit.body.health,unit.aim,unit.firing,unit.fall_time>=0])
		var chase: Dictionary=cases.get(key,{})
		var boards:=barricades.snapshot(key,peer.global_position,eye,radius_sq)
		var active:=not rows.is_empty() or not chase.is_empty() or not boards.is_empty()
		if active or reported.get(key,false):
			Online.broadcast_world("pursuit_state",{"seq":sequence,"stars":level(chase.get("heat",0)),"search":chase.get("hidden",0)>3,"units":rows,"boards":boards,"heat":int(chase.get("heat",0))},not active,key)
		reported[key]=active
	for key in reported.keys():
		if not game.observer.remote.has(key): reported.erase(key)

func receive(sender: String, kind: String, packet: Dictionary) -> void:
	if not kind.begins_with("pursuit_"): return
	if kind=="pursuit_arrive":
		if master() and game.world.layout_id.trim_suffix("Day").trim_suffix("Night") in ["WorldCity","WorldJungle"]:
			accept_harbor_heat(sender,int(packet.get("heat",0)))
		return
	if kind=="pursuit_hit":
		if not master() or not packet.get("hits") is Dictionary: return
		var source=driver(sender)
		if not is_instance_valid(source): return
		for k in packet.hits.keys().slice(0,MAX_UNITS):
			var unit=units.get(int(k))
			if not unit or source.global_position.distance_squared_to(unit.body.global_position)>600.0*600.0: continue
			var n:=clampf(float(packet.hits[k]),0,10000)
			if is_finite(n): game.arena.damage(unit.body,n,source)
		return
	if master() or sender!=net.master: return
	if kind=="pursuit_wreck":
		var id:=int(packet.get("id",-1))
		var at=packet.get("pos")
		if units.has(id):
			if at is Vector3 and at.is_finite(): units[id].body.global_position=at
			remove_unit(id,true)
		elif packet.get("air",false) and at is Vector3 and at.is_finite() and game.car.global_position.distance_squared_to(at)<260.0*260.0:
			preload("res://race/orbital/aircraft_crash.gd").burst(game.arena,at,Vector3.RIGHT,Vector3.FORWARD)
	elif kind=="pursuit_shot":
		var unit=units.get(int(packet.get("id",-1)))
		if unit and packet.get("p") is Vector3 and packet.p.is_finite() and packet.get("d") is Vector3 and packet.d.is_normalized():
			if packet.get("weapon","")=="Laser" and unit.mount:
				unit.laser_length=clampf(float(packet.get("length",0)),0,500)
				unit.laser_remaining=0.15
			else: unit.show_projectile(packet.p,packet.d)
	elif kind=="pursuit_state":
		if int(packet.get("seq",-1))<=remote_sequence or not packet.get("units") is Array: return
		remote_sequence=int(packet.seq)
		net_level=clampi(int(packet.get("stars",0)),0,5)
		net_heat=clampi(int(packet.get("heat",Rules.data.thresholds[net_level-1] if net_level>0 else 0)),0,int(Rules.data.thresholds.back()))
		if net_heat>=game.arrival_heat: game.arrival_heat=0
		net_search=bool(packet.get("search",false))
		if packet.get("boards") is Array: barricades.apply(packet.boards)
		var seen:={}
		for row in packet.units.slice(0,MAX_UNITS):
			if not row is Array or row.size() not in [8,9] or not Rules.data.units.has(row[1]): continue
			if not row[3] is Transform3D or not row[3].is_finite() or not row[4] is Vector3 or not row[4].is_finite() or not row[6] is Vector3 or not row[6].is_finite(): continue
			var id:=int(row[0])
			seen[id]=true
			var unit=units.get(id)
			if not unit: unit=spawn_unit(row[1],row[2],row[3],id)
			unit.proxy_pose=row[3]
			unit.proxy_velocity=row[4]
			unit.proxy_age=0.0
			unit.body.health=clampf(float(row[5]),0,unit.body.max_health)
			unit.visual.set_damage_stage(unit.body.damage_stage())
			unit.aim=row[6]
			unit.firing=row[7]
			if row.size()==9 and row[8] and unit.aircraft: unit.start_fall()
		for id in units.keys():
			if not seen.has(id): remove_unit(id)
