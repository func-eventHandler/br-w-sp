extends Node3D

signal entered(type: String, id: String)
signal pickup(id: String, kind: String)
const SHOPS := {"SafeHouse":Color("#4592e9"),"TicketMaster":Color("#fcf649"),"WeaponShop":Color("#fa2e24"),"SprayShop":Color("#fb57a3"),"TuneShop":Color("#79ef44")}
var places: Array[Dictionary] = []
var player
var world_sync
var locked_marker := ""
var occupied := {}
var clock := 0.0
var materials := {}
## Seamless world: one set of places for all regions. Closed toll gates become travel markers
## that explain how to unlock the region behind them.
var seamless := false
var region := ""
var closed_gates := {}
## Places with vehicle switch markers: the regions plus the casino island's pier.
const RoamSpace := preload("res://worlds/roam_space.gd")
const SWITCH_PLACES := ["City","Desert","Snow","Jungle","Industrial","Casino"]
## Casino island game markers (see roam/casino/casino.gd).
const CASINO_GAMES := ["CasinoRoulette","CasinoBlackjack","CasinoSlots","CasinoBigSix","CasinoRaces"]
## Table games with a marker per seat (Casino<Game>Seat<n>); only seat 1 goes on the map.
const CASINO_TABLES := ["CasinoRoulette","CasinoBlackjack","CasinoBigSix","CasinoPoker"]
## The game markers stand indoors, one per seat, so they are this much of the usual size.
const CASINO_MARKER_SCALE := 0.4

func build(world, driver, start_region: String) -> void:
	player = driver
	region = start_region
	for key: String in world.markers:
		var type := ""
		var id := key.get_slice("_",0)
		var art := ""
		var color := Color.WHITE
		var permanent := false
		if key.ends_with("_PickUp"):
			if id in Campaign.state.collected:
				continue
			type = "pickup"
			art = icon(id)
			color = Color.GOLD if art.begins_with("Ticket") else Color("#c9e7dc")
			permanent = art in ["Ticket","TicketBoss","CashStash","NuclearDetonator","Trophy"]
		elif key.ends_with("_Marker"):
			for shop: String in SHOPS:
				if id.begins_with(shop):
					type = shop
					color = SHOPS[shop]
					break
			if id.begins_with("SpecialMission") or id.begins_with("BossEndChallenge") or id == "DailyChallenge":
				type = "event"
				if id.begins_with("BossEndChallenge") and not Campaign.allowed("BossEnd"):
					continue
				var previous := {"SpecialMissionCoastGuard":"SpecialMissionSpeedBoat","SpecialMissionStealth":"SpecialMissionCoastGuard","SpecialMissionDogfight":"SpecialMissionConvoy","SpecialMissionAC130":"SpecialMissionDogfight"}
				if previous.has(id) and not previous[id] in Campaign.state.specials:
					continue
			elif id == "CasinoIsland":
				type = "island"
				color = Color("#c0392b")
			elif id in CASINO_GAMES or (id.begins_with("Casino") and "Seat" in id and id.get_slice("Seat", 0) in CASINO_TABLES):
				type = "casino"
				color = Color("#f2b84b")
			elif id.begins_with(region + "To"):
				type = "travel"
				color = Color("#67c8f2")
			elif (seamless or id.begins_with("Casino")) and switch_region(id) != "":
				type = "switch"
			elif id.begins_with(region) and "To" in id:
				type = "switch"
		if type == "":
			continue
		for pose: Transform3D in world.markers[key]:
			var object: Node3D
			if type == "pickup":
				var sprite := Sprite3D.new()
				sprite.texture = load("res://race/art/%s.png" % art)
				sprite.pixel_size = 2.0 / maxf(1.0,sprite.texture.get_height())
				sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				sprite.no_depth_test = false
				object = sprite
			elif type == "island":
				object = Node3D.new()      # map icon only
			else:
				var marker := MeshInstance3D.new()
				var row := ["TicketMaster","SafeHouse","SprayShop","WeaponShop","TuneShop","event"].find(type)
				row = maxi(0,row)
				if not materials.has(row):
					var mat := ShaderMaterial.new()
					mat.shader = preload("res://roam/marker.gdshader")
					mat.set_shader_parameter("atlas",preload("res://roam/art/WorldMarker_Texture.png"))
					mat.set_shader_parameter("row",float(row))
					materials[row] = mat
				marker.mesh = preload("res://roam/art/world_marker.obj")
				marker.material_override = materials[row]
				if type == "travel":
					var stretch := 1.75 if id.ends_with("Jungle") else 3.0
					marker.scale = Vector3(stretch,1.0,stretch)
				elif type == "casino":
					marker.scale = Vector3.ONE * CASINO_MARKER_SCALE

				object = marker
			add_child(object)
			object.position = pose.origin
			places.append({"type":type,"id":id,"color":color,"node":object,"pos":pose.origin,"visible":true,
				"permanent":permanent,"art":art,"return_at":0.0,"priority":SHOPS.has(type) or type == "event",
				"region":"" if id in Campaign.EXTRA_MISSIONS else _progress_region(type, pose.origin),
				"no_map":type == "casino" and "Seat" in id and not id.ends_with("Seat1")})
			var item: Dictionary = places.back()
			item.enter_squared = pow(trigger_distance(item), 2)
			item.leave_squared = pow(leave_distance(item), 2)

	for gate: String in closed_gates:
		var marker := _marker_mesh(0)
		marker.scale = Vector3(3.0,1.0,3.0)
		add_child(marker)
		marker.position = closed_gates[gate]
		places.append({"type":"travel","id":gate,"color":Color("#67c8f2"),"node":marker,"pos":marker.position,"visible":true,
			"permanent":false,"art":"","return_at":0.0,"priority":false})
		var item: Dictionary = places.back()
		item.enter_squared = pow(trigger_distance(item), 2)
		item.leave_squared = pow(leave_distance(item), 2)

	# Seamless world: every border crossing shows the neighbouring region's shield on the minimap
	# (map icon only; closed gates above already have a working marker)
	if seamless:
		for key: String in world.markers:
			if not (key.begins_with("Gate") and key.ends_with("_Marker")):
				continue
			var gate := key.trim_prefix("Gate").trim_suffix("_Marker")
			if not "To" in gate or closed_gates.has(gate):
				continue
			var spot := Node3D.new()
			add_child(spot)
			spot.position = world.markers[key][0].origin
			places.append({"type":"travel","id":gate,"color":Color("#67c8f2"),"node":spot,"pos":spot.position,"visible":true,
				"permanent":true,"art":"","return_at":0.0,"priority":false,"map_only":true,"enter_squared":-1.0,"leave_squared":0.0})

func _marker_mesh(row: int) -> MeshInstance3D:
	var marker := MeshInstance3D.new()
	if not materials.has(row):
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://roam/marker.gdshader")
		mat.set_shader_parameter("atlas",preload("res://roam/art/WorldMarker_Texture.png"))
		mat.set_shader_parameter("row",float(row))
		materials[row] = mat
	marker.mesh = preload("res://roam/art/world_marker.obj")
	marker.material_override = materials[row]
	return marker

## Seamless world: pickups, events and shops belong to the region they stand in and stay off
## while it is locked (world_rules.gd). Switch, travel and casino markers always work.
func _progress_region(type: String, pos: Vector3) -> String:
	if not seamless or not (type == "pickup" or type == "event" or SHOPS.has(type)):
		return ""
	return RoamSpace.region_at(pos)

func _locked(item: Dictionary) -> bool:
	var r: String = item.get("region", "")
	return r != "" and not Campaign.region_open(r)

## The place prefix of a vehicle switch marker such as IndustrialCarToBoat, or "".
func switch_region(id: String) -> String:
	for prefix: String in SWITCH_PLACES:
		if id.begins_with(prefix):
			var rest := id.trim_prefix(prefix)
			for body in ["Car","Boat","Helicopter"]:
				if rest.begins_with(body + "To"):
					return prefix
	return ""

func icon(id: String) -> String:
	for key in ["TicketBoss","Ticket","CashStash","NuclearDetonator","TimeTrial","Demolition","Rampage","Intel","Nitro","Repair","Ammo","Detonator","Cash","Trophy"]:
		if id.begins_with(key) and not id.ends_with("Information"):
			return key
	return "Information"

func trigger_distance(item: Dictionary) -> float:
	if item.type == "casino":
		return 3.0
	if item.type == "island":
		return 0.0
	if item.type == "travel":
		return 8.75 if item.id.ends_with("ToJungle") else 15.0
	return 5.5

func leave_distance(item: Dictionary) -> float:
	if item.type == "casino":
		return 6.0
	if item.type == "travel":
		return 17.5 if item.id.ends_with("ToJungle") else 30.0
	return 10.0

# A spawn dummy and its return marker may have different names at the same
# position. Inhibit every overlapping marker until the car actually leaves it.
func suppress_arrival(pos: Vector3) -> void:
	for item in places:
		if item.type != "pickup" and pos.distance_squared_to(item.pos) <= item.leave_squared:
			occupied[item.node] = true
			item.node.hide()

func _physics_process(delta: float) -> void:
	if not is_instance_valid(player):
		return
	clock += delta
	var at: Vector3 = player.global_position
	var switch_prefix := str(Campaign.state.world) + str(Campaign.state.body) + "To"
	for item in places:
		if _locked(item):
			# hidden from the world and the minimap until the region opens
			item.node.hide()
			if item.visible:
				item.visible = false
				item.locked_hidden = true
			continue
		if item.get("locked_hidden", false):
			item.erase("locked_hidden")
			item.visible = true
		if item.type == "switch":
			var id := str(item.id)
			if seamless or id.begins_with("Casino"):
				item.visible = id.trim_prefix(switch_region(id)).begins_with(str(Campaign.state.body) + "To")
			else:
				item.visible = id.begins_with(switch_prefix)
			if not item.visible:
				item.node.hide()
				continue
		var distance: float = item.pos.distance_squared_to(at)
		if not item.visible:
			if not item.permanent and clock > item.return_at and distance > 150:
				item.visible = true
			else:
				continue
		if occupied.has(item.node):
			if distance <= item.leave_squared:
				item.node.hide()
				continue
			occupied.erase(item.node)
		item.node.visible = distance < 68000
		if item.type == "pickup":
			if distance < 9 and player.health>0 and not player.has_meta("block_pickups"):
				if not world_sync or world_sync.claim_pickup(item.node):
					collect(item)
		elif distance < item.enter_squared:
			suppress_arrival(player.global_position)
			locked_marker = item.id
			entered.emit(item.type,item.id)
			return


func collect(item: Dictionary) -> void:
	item.visible = false
	item.node.hide()
	item.return_at = clock + 15.0
	pickup.emit(item.id,item.art)
	if item.permanent:
		Campaign.add_unique(Campaign.state.collected,item.id)
		Campaign.save()
