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

func build(world, driver, region: String) -> void:
	player = driver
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
			elif id.begins_with(region + "To"):
				type = "travel"
				color = Color("#67c8f2")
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

				object = marker
			add_child(object)
			object.position = pose.origin
			places.append({"type":type,"id":id,"color":color,"node":object,"pos":pose.origin,"visible":true,
				"permanent":permanent,"art":art,"return_at":0.0,"priority":SHOPS.has(type) or type == "event"})
			var item: Dictionary = places.back()
			item.enter_squared = pow(trigger_distance(item), 2)
			item.leave_squared = pow(leave_distance(item), 2)

func icon(id: String) -> String:
	for key in ["TicketBoss","Ticket","CashStash","NuclearDetonator","TimeTrial","Demolition","Rampage","Intel","Nitro","Repair","Ammo","Detonator","Cash","Trophy"]:
		if id.begins_with(key) and not id.ends_with("Information"):
			return key
	return "Information"

func trigger_distance(item: Dictionary) -> float:
	if item.type == "travel":
		return 8.75 if item.id.ends_with("ToJungle") else 15.0
	return 5.5

func leave_distance(item: Dictionary) -> float:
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
		if item.type == "switch":
			item.visible = str(item.id).begins_with(switch_prefix)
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
