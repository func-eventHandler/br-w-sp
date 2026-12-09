extends RefCounted

const IDS := ["BRWCanyon","BRWEscapePlan","BRWCoreDefense"]
const Document := preload("res://frontend/editor/track_document.gd")
const Strike := preload("res://race/orbital/strike.gd")
const Flight := preload("res://race/orbital/support_flight.gd")
var clock := 5.0
var wave := 0

static func course(id: String) -> Dictionary:
	if id=="BRWCoreDefense": return preload("res://race/defense/operations.gd").course()
	var canyon := id == "BRWCanyon"
	var doc := Document.new()
	doc.open_original("RedCanyon1" if canyon else "UrbanChaos1")
	var data := doc.data
	var event: Dictionary = data.event
	event.merge({"Title":"BRW Canyon" if canyon else "BRW Escape Plan","Ticket":"","PrizeMoney":0,
		"GameMode":"Battle" if canyon else "Trial","Music":"BackFire_Music" if canyon else "Velocity_Music",
		"Enemies":"CanyonRival" if canyon else "", "Target":180000,"PrestigeTarget":110000,
		"Goal":"Beat the R8 to the finish or wreck it. Your car is unarmed. Watch the sky." if canyon else
		"Get the van across the city within three minutes. Dodge the blockades and incoming air support."},true)
	if canyon:
		data.environment.merge({"night":true,"color":[48,49,66],"fog":[80,620]},true)
		event.CustomDrivers={"CanyonRival":{"model":"AudiR8","skin":4,"primary":"None","secondary":"OrbitalStrikeCannon",
			"behavior":"RaceOnly","health":130.0,"max_speed":93.0,"turn_gain":2.1,"acceleration_gain":0.066,
			"lookahead":0.93,"lane":1.4}}
	else:
		# Alternate the occupied lane so each blockade has a drivable passage.
		var points: Array = data.layout.route
		# Urban Chaos has walls of containers and closed transfer gates along the racing line.
		# Keep the scenery off the road and reserve a clear lane for the unarmed van.
		for kind in ["RoadBlockConcrete_Object","ContainerRed_Object","CityToSnowDoor_Object","CityToDesertDoor_Object","CrateBigExplosive_Object","OilDrumExplosive_Object","CrateBig_Object","StorageCrate_Object"]:
			if not data.layout.markers.has(kind): continue
			var keep: Array=[]
			var clearance:=13.0 if ("Door" in kind or "Container" in kind) else 5.5
			for at in data.layout.markers[kind]:
				var center:=Document.vector(at)
				var blocks_road:=false
				for point in points:
					if center.distance_squared_to(Document.vector(point))<clearance*clearance:
						blocks_road=true
						break
				if not blocks_road: keep.append(at)
			data.layout.markers[kind]=keep
		for i in range(38,points.size()-30,61):
			var p := Document.vector(points[i])
			var forward := p.direction_to(Document.vector(points[i+1])).slide(Vector3.UP).normalized()
			if forward.is_zero_approx(): continue
			var pose := Basis.looking_at(forward)
			var side := 1.0 if (i/61)%2 else -1.0
			var q := pose.get_rotation_quaternion()
			for prop in (["RoadBlockConcrete_Object"] if (i/61)%3==0 else ["OilDrumExplosive_Object"]):
				var at := p + pose.x*side*(6.6 if prop.begins_with("Road") else 4.8)
				if not data.layout.markers.has(prop): data.layout.markers[prop]=[]
				data.layout.markers[prop].append([at.x,at.y,at.z,q.x,q.y,q.z,q.w])
	return data

func update(race, dt: float) -> void:
	var player = race.player
	if player.health <= 0: return
	clock -= dt
	if clock>0: return
	var canyon: bool = race.toolkit_id=="BRWCanyon"
	var emitter: Node3D = race.cars[1] if canyon else race
	if canyon and (emitter.health<=0 or emitter.global_position.distance_to(player.global_position)>500): return
	var id := "OrbitalStrikeCannon" if canyon else ("Gunship" if wave%2==0 else "Bomber")
	var lead := Strike.CHARGE if canyon else Flight.LEAD_IN + (Flight.BOMB_FALL if id=="Bomber" else 0.0)
	var points := predicted_route(race,lead)
	var spec: Dictionary = race.arena.weapons[id].duplicate(true)
	# The support kits are balanced for free roam. These repeated passes leave room
	# to recover from a glancing hit while the player has no weapons.
	if id=="Bomber": spec.blast_damage=55.0
	if id=="Gunship": spec.damage=6.0
	race.arena.orbital.fire_path(emitter,spec,points)
	wave+=1
	clock=10.5 if canyon else 4.8

func predicted_route(race, delay: float) -> PackedVector3Array:
	var car = race.player
	var loc: Dictionary = race.states[0].loc
	var road: Transform3D = race.path.sample(loc.offset)
	var velocity: Vector3 = car.velocity.slide(Vector3.UP)
	var along := velocity.dot(-road.basis.z)
	var lateral := clampf((car.global_position-road.origin).dot(road.basis.x),-12.0,12.0)
	var slip := clampf(velocity.dot(road.basis.x),-5.0,5.0)
	var points := PackedVector3Array()
	for i in 9:
		var t := delay + i*0.16
		var ahead: Transform3D = race.path.sample(loc.offset+along*t)
		var aim := ahead.origin + ahead.basis.x*(lateral+slip*minf(t,1.0))
		if loc.distance>14.0: aim = car.global_position+velocity*t
		var query := PhysicsRayQueryParameters3D.create(aim+Vector3.UP*5,aim+Vector3.DOWN*18,1<<17)
		var hit: Dictionary = car.get_world_3d().direct_space_state.intersect_ray(query)
		var point: Vector3 = hit.get("position",aim)
		if points.is_empty() or points[-1].distance_squared_to(point)>0.01: points.append(point)
	# A stationary driver or a clamped finish offset can produce a single target.
	if points.size()==1: points.append(points[0]-road.basis.z)
	return points
