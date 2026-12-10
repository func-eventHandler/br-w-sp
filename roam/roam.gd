extends Node3D

var pursuit
var minigames

func default_song() -> String:
	return str(Campaign.events.get("World"+str(Campaign.state.world)+Campaign.BUILD.time_of_day,{}).get("Music","Trailblazer_Music"))

signal playable
var loaded := false
signal shop_requested(shop: String, vehicle: String)
signal briefing_requested(event: String)
## The casino's Sunshine Cup race (CasinoSunshine marker); main.gd runs it.
signal casino_race_requested
signal pause_requested
signal travel_requested(pursuit_heat: int)
const WORLD := preload("res://worlds/world.tscn")
const CAR := preload("res://vehicles/vehicle.tscn")
const RoamSpace := preload("res://worlds/roam_space.gd")
const Casino := preload("res://roam/casino/casino.gd")
var world
var car
var arena
var traffic
var mission
var locations
var defenses
var hud
var held_weapons: Array = []
var browsing := false
var switching_vehicle := false
var arrival_heat := 0
var suspended := false
var observer
var safe_pose := Transform3D.IDENTITY
var save_timer := 0.0
var objective_dots: Array = []
var gates := {"Desert":"CityToDesertDoor_Object","Snow":"CityToSnowDoor_Object","Jungle":"CityToJungleDoor_Object"}
## All five regions share one world (see worlds/roam_space.gd). The current region follows the car.
## Online sessions keep the separate regions.
var seamless := false
var region_timer := 0.0
var casino

func _ready() -> void:
	var region := str(Campaign.state.world)
	seamless = bool(Campaign.BUILD.get("seamless_roam")) and not is_in_group("online_game") \
		and ResourceLoader.exists("res://worlds/layouts/WorldRoam.json")
	world = WORLD.instantiate()
	add_child(world)
	var progressive:=OS.has_feature("web") and is_in_group("online_game")
	if progressive:
		# Insert world bodies into Jolt during each build slice. Enabling one large
		# dormant collision tree at spawn forces a single broadphase rebuild.
		world.process_mode=Node.PROCESS_MODE_PAUSABLE
		process_mode=Node.PROCESS_MODE_DISABLED
	if seamless:
		await world.build("WorldRoam" + Campaign.BUILD.time_of_day,{},{"start_region":region})
	else:
		await world.build("World" + region + Campaign.BUILD.time_of_day,{},{},get_tree() if progressive else null)
	if progressive:
		await get_tree().process_frame
		Online.load_mark("Landmarks and collision areas")
	for saved: String in Campaign.state.landmarks:
		world.replace_landmark(saved)
	if region == "City" or seamless:
		for key in gates:
			if Campaign.region_open(key):
				for body in world.props.get(gates[key],[]):
					body.queue_free()
				world.props.erase(gates[key])
	arena = preload("res://race/combat_arena.gd").new()
	add_child(arena)
	arena.prop_destroyed.connect(prop_destroyed)
	arena.register_props(world.props)
	safe_pose = world.spawn_transform()
	if seamless and world.markers.has("SafeHouse%s_Marker" % region):
		safe_pose = world.markers["SafeHouse%s_Marker" % region][0]
	var marker := spawn_marker(str(Campaign.state.spawn))
	if world.markers.has(marker):
		safe_pose = world.markers[marker][0]
	var pose := safe_pose
	var stored: Array = Campaign.state.checkpoint
	if stored.size() == 4:
		var at := Vector3(stored[0],stored[1],stored[2])
		var heading := float(stored[3])
		# Checkpoints are saved in the coordinates of the world they were made in.
		var space := str(Campaign.state.get("checkpoint_space","region"))
		if seamless and space != "roam":
			at = RoamSpace.to_world(region,at)
			heading += RoamSpace.yaw(region)
		elif not seamless and space == "roam":
			at = RoamSpace.to_local(region,at)
			heading -= RoamSpace.yaw(region)
		pose = Transform3D(Basis(Vector3.UP,heading),at)
	if progressive:
		await get_tree().process_frame
		Online.load_mark("Player vehicle")
	build_car(pose)
	mission = preload("res://roam/activities.gd").new()
	add_child(mission)
	mission.region = world
	mission.player = car
	mission.updated.connect(update_objectives)
	var island := Casino.placement(seamless,region)
	if not island.is_empty():
		casino = Casino.new()
		add_child(casino)
		casino.setup(world,island[0])
	if seamless:
		var patch = preload("res://roam/bridge_patch.gd").new()
		add_child(patch)
		patch.setup(world)
		var rules = preload("res://roam/world_rules.gd").new()
		rules.name = "WorldRules"
		add_child(rules)
		rules.setup(self, world)
	locations = preload("res://roam/locations.gd").new()
	add_child(locations)
	locations.seamless = seamless
	if seamless:
		for key in gates:
			if not Campaign.region_open(key) and not world.props.get(gates[key],[]).is_empty():
				locations.closed_gates["CityTo" + key] = world.props[gates[key]][0].global_position
	if progressive:
		await get_tree().process_frame
		Online.load_mark("Markers")
	locations.build(world,car,region)
	locations.suppress_arrival(car.global_position)
	locations.entered.connect(entered)
	locations.pickup.connect(collected)
	traffic = preload("res://roam/traffic.gd").new()
	add_child(traffic)
	if progressive:
		await get_tree().process_frame
		Online.load_mark("Traffic and HUD")
	traffic.build("Roam" if seamless else region,car,arena)
	traffic.wrecked.connect(traffic_wreck)
	traffic.pickup.connect(collected)
	if ResourceLoader.exists("res://worlds/defenses.gd"):
		defenses = load("res://worlds/defenses.gd").new()
		add_child(defenses)
		defenses.setup(world,car,arena)
		defenses.cash_collected.connect(collected.bind("DefenseCash","Cash"))
	hud = preload("res://roam/roam_hud.gd").new()
	add_child(hud)
	hud.map.setup(region,car,locations.places)
	hud.map.seamless = seamless
	mission.message.connect(hud.notice)
	if Campaign.state.welcome:
		hud.notice("Find a ticket, then drive to the yellow Ticket Office marker on your minimap.")
		Campaign.state.welcome = false
	pursuit=preload("res://roam/pursuit/director.gd").new()
	add_child(pursuit)
	pursuit.bind(self,"Roam" if seamless else region)
	preload("res://frontend/debug/pursuit_range.gd").install(self)
	if progressive:
		await get_tree().process_frame
		Online.load_mark("World music")
	GameAudio.play_song(default_song())
	if seamless:
		update_region()

	if progressive:
		await get_tree().process_frame
		process_mode=Node.PROCESS_MODE_INHERIT
	loaded=true
	playable.emit()

## Markers that opened a loading transition in separate-region mode are prefixed with Gate.
func spawn_marker(marker: String) -> String:
	if seamless and not world.markers.has(marker) and world.markers.has("Gate" + marker):
		return "Gate" + marker
	return marker

func update_region(force := false) -> void:
	var region := RoamSpace.region_at(car.global_position)
	if region == str(Campaign.state.world) and not force:
		return
	Campaign.state.world = region
	world.set_region(region)
	hud.map.set_region(region)
	locations.region = region
	# a locked region's safe house is closed, so wrecks there still return you to the last open one
	if Campaign.region_open(region) and world.markers.has("SafeHouse%s_Marker" % region):
		safe_pose = world.markers["SafeHouse%s_Marker" % region][0]
	GameAudio.play_song(default_song())

func vehicle_id() -> String:
	return {"Boat":"SpeedBoat","Helicopter":"Apache"}.get(Campaign.state.body,Campaign.state.car)

func build_car(pose: Transform3D) -> void:
	var id := vehicle_id()
	var kit := Campaign.loadout(id)
	car = CAR.instantiate()
	car.configure(id,kit.skin,true)
	add_child(car)
	car.apply_upgrades(kit.upgrades.get("engine",0),kit.upgrades.get("armor",0),kit.upgrades.get("handling",0))
	car.respawn_at(Transform3D(pose.basis,pose.origin + Vector3.UP * 0.25))
	car.unlimited_health = kit.unlimited_health
	arena.register_vehicle(car,id,kit)
	car.destroyed.connect(wreck.call_deferred)

func remember() -> void:
	if minigames and not minigames.state.is_empty(): return
	var trespassing: bool = has_node("WorldRules") and $WorldRules.trespassing != ""
	if is_instance_valid(car) and car.health > 0 and car.position.y > -3 and not trespassing:
		var pos: Vector3 = car.position
		Campaign.state.checkpoint = [pos.x,pos.y,pos.z,car.rotation.y]
		Campaign.state.checkpoint_space = "roam" if seamless else "region"
	Campaign.save()

func suspend(on: bool) -> void:
	if on and is_instance_valid(car):
		arena.leave_br5_view(car)
		arena.orbital.cancel_targeting()
		arena.modifiers.crosshair.hide()
		car.release_mouse()
	if on and has_node("WreckSequence"):
		$WreckSequence.restore_clock()
	suspended = on
	car.menu_protected = suspended or browsing
	traffic.player_protected = car.menu_protected
	if has_node("WreckSequence"): $WreckSequence.screen.visible=not suspended
	hud.visible = not on
	if is_in_group("online_game"):
		car.set_meta("input_suspended",on)
		locations.set_physics_process(not on and not browsing)
	else:
		process_mode = Node.PROCESS_MODE_DISABLED if on else Node.PROCESS_MODE_INHERIT

## Shops lock the parked vehicle and marker while the hub's traffic, water,
## moving props and ambient sounds continue on their normal clocks.
func hold_for_shop(on: bool, changed := false) -> void:
	if on and is_instance_valid(car): arena.leave_br5_view(car)
	browsing = on
	hud.visible = not on
	locations.set_physics_process(not on)
	car.menu_protected = suspended or browsing
	traffic.player_protected = car.menu_protected
	if defenses:
		defenses.set_physics_process(not on or is_in_group("online_game"))
	if on:
		car.stop_motion()
		car.driving_enabled = false
		car.set_physics_process(false)
		car.collision_layer = 0
		arena.set_gun_sound(car,"",false)
		held_weapons = arena.rigs.get(car,[])
		arena.rigs.erase(car)
		return
	var marker_key: String = locations.locked_marker + "_Marker"
	if world.markers.has(marker_key):
		safe_pose = world.markers[marker_key][0]
	if changed:
		replace_driver(safe_pose)
	else:
		arena.rigs[car] = held_weapons
		car.collision_layer = 2
		car.set_physics_process(true)
		car.driving_enabled = true
		car.respawn_at(Transform3D(safe_pose.basis,safe_pose.origin + Vector3.UP * 0.25))
	held_weapons = []
	car.chase_camera.make_current()
	locations.suppress_arrival(car.global_position)
	remember()


func replace_driver(pose: Transform3D) -> void:
	var previous = car
	remove_child(previous)
	previous.queue_free()
	build_car(pose)
	locations.player = car
	mission.player = car
	traffic.player = car
	if defenses:
		defenses.target = car
	hud.map.player = car

func _unhandled_input(event: InputEvent) -> void:
	var online = get_node_or_null("/root/Online")
	if suspended or browsing or (online and online.typing):
		return
	if event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		pause_requested.emit()
	elif event.is_action_pressed("map"):
		hud.map.set_expanded(not hud.map.expanded)
	elif event.is_action_pressed("reset_vehicle") and car.health > 0 and not car.has_meta("minigame"):
		recover()
	elif event is InputEventKey and event.pressed and not event.echo and Campaign.state.landmarks.size() >= 4:
		var index := int(event.keycode) - KEY_1
		if index >= 0 and index < 5:
			change_world(["City","Desert","Snow","Jungle","Industrial"][index],"SafeHouse")

func _physics_process(delta: float) -> void:
	if not is_instance_valid(car) or suspended or browsing:
		return
	var can_drive: bool = car.accepts_player_input()
	arena.player_weapons(car,can_drive,delta)
	hud.refresh(delta,car,arena,mission)
	if seamless:
		region_timer -= delta
		if region_timer <= 0.0:
			region_timer = 0.5
			update_region()
	if car.health > 0 and car.position.y < -52:
		recover()
	save_timer += delta
	if save_timer >= 30:
		save_timer = 0
		remember()

func traffic_wreck(id: String) -> void:
	mission.destroyed(id)
	Campaign.state.kills += 1

func prop_destroyed(id: String, _pos: Vector3, _attacker: Node) -> void:
	if mission:
		mission.destroyed(id)
	if id.to_lower().begins_with("landmark") and not "destroyed" in id.to_lower():
		world.replace_landmark(id)
		Campaign.add_unique(Campaign.state.landmarks,id)
		hud.notice(Campaign.text_for("LandmarkInformation"))
		Campaign.save()

func wreck() -> void:
	if is_instance_valid(car): arena.leave_br5_view(car)
	if car.health > 0 or car.has_meta("wreck_active"):
		return
	Campaign.state.wrecks += 1
	preload("res://vehicles/wreck_sequence.gd").start(self,car,arena,recover)

func recover() -> void:
	if minigames and not minigames.state.is_empty():
		minigames.recover()
		return
	car.show()
	car.repair()
	car.driving_enabled = true
	car.respawn_at(Transform3D(safe_pose.basis,safe_pose.origin + Vector3.UP * 0.45))
	arena.refill(car)
	locations.suppress_arrival(car.global_position)
	if mission.id != "":
		mission.finish(false)

func collected(id: String, kind: String) -> void:
	if car.has_meta("block_pickups") or car.health<=0: return
	match kind:
		"Repair":
			car.repair()
		"Nitro":
			car.add_boost(5.5)
		"Ammo":
			arena.refill(car,true)
		"Cash","CashStash":
			Campaign.state.money += 50000 if kind == "CashStash" else 1000
			#hud.notice("$50,000" if kind == "CashStash" else "$1,000")
		"Ticket","TicketBoss":
			Campaign.add_unique(Campaign.state.tickets,id)
			hud.notice("%s found! Drive to the yellow Ticket Office." % id.capitalize())
		"TimeTrial","Rampage","Demolition":
			if "Industrial" in id:
				var body := "Boat" if id.ends_with("B") else ("Helicopter" if id.ends_with("C") else "Car")
				if Campaign.state.body != body:
					hud.notice("Return in a %s." % body.to_lower())
					return
			mission.begin(id)
			return
		"NuclearDetonator","Detonator":
			preload("res://roam/detonator.gd").activate(self,world,arena,car,hud,id,car.position)
			if kind == "NuclearDetonator" and Campaign.count_prefix(Campaign.state.collected,"NuclearDetonator") >= 11:
				car.unlimited_health = true
				car.repair()
			#hud.notice(Campaign.text_for("NuclearDetonatorInformation","Detonator activated"))
		"Information","Intel":
			hud.notice(Campaign.text_for(id))
		"Trophy":
			hud.notice("Hold N for nitro")
	var sound: String = {"TicketBoss":"Ticket","Intel":"Information"}.get(kind,kind)
	GameAudio.sfx(sound + ("Pickup_SFX" if sound == "NuclearDetonator" else "PickUp_SFX"))

func entered(type: String, id: String) -> void:
	if browsing or suspended or mission.id != "" or (minigames and not minigames.state.is_empty()):
		return
	locations.locked_marker = id
	if type in locations.SHOPS:
		if pursuit and pursuit.wanted_now():
			hud.notice("Lose the police to enter the shop.")
			return
		if Campaign.state.body != "Car" or (type == "WeaponShop" and vehicle_id() in ["Tank","Autobot"]):
			hud.notice(Campaign.text_for("WeaponShopUnavailable","Return in a car."))
			return
		safe_pose = world.markers[id + "_Marker"][0]
		Campaign.state.spawn = id + "_Marker"
		remember()
		shop_requested.emit(type,vehicle_id())
	elif type == "event":
		var event_id := id
		if id == "DailyChallenge":
			event_id = Campaign.day_event()
		if id.begins_with("BossEnd"):
			event_id = "BossEnd"
		if not Campaign.allowed(event_id):
			hud.notice(Campaign.text_for(event_id + "Requirements","Complete the preceding mission first."))
			return
		remember()
		briefing_requested.emit(event_id)
	elif type == "travel":
		var region := id.trim_prefix(str(Campaign.state.world)+"To")
		if seamless:
			# Only closed toll gates remain as travel markers in the seamless world.
			region = id.get_slice("To",1)
			if not Campaign.region_open(region):
				hud.notice(Campaign.text_for(str(Campaign.REGION_KEYS[region])+"Requirements"))
		elif Campaign.region_open(region):
			change_world(region,region+"From"+str(Campaign.state.world))
		else:
			hud.notice(Campaign.text_for(str(Campaign.REGION_KEYS[region])+"Requirements"))
	elif type == "casino":
		if Campaign.state.body != "Car":
			hud.notice("Return in a car.")
			return
		play_casino(id)
	elif type == "switch":
		var place: String = locations.switch_region(id)
		var parts := id.trim_prefix(place).split("To")
		if parts.size() == 2 and parts[0] == Campaign.state.body:
			switch_driver(parts[1],"%s%sFrom%s_Marker" % [place,parts[1],parts[0]])

## Opens one of the casino island's games (marker id such as CasinoBlackjack).
func play_casino(id: String) -> void:
	if id == "CasinoSunshine":
		if pursuit and pursuit.wanted_now():
			hud.notice("Lose the police before you race.")
			return
		remember()
		casino_race_requested.emit()
		return
	# table markers are per seat: Casino<Game>Seat<n>
	var seat := -1
	if "Seat" in id:
		seat = int(id.get_slice("Seat", 1)) - 1
		id = id.get_slice("Seat", 0)
	if not casino or not casino.games.has(id):
		return
	var game = casino.games[id]
	hold_for_shop(true)
	car.release_mouse()
	game.open(self, seat)
	await game.closed
	hold_for_shop(false)

func switch_driver(body: String, destination: String) -> void:
	if not world.markers.has(destination):
		return
	switching_vehicle = true
	hold_for_shop(true)
	var veil := CanvasLayer.new()
	veil.layer = 10
	add_child(veil)
	var fade := preload("res://frontend/scene_fade.gd")
	await fade.fade(veil,1.0,0.5)
	Campaign.state.body = body
	Campaign.state.spawn = destination
	locations.locked_marker = destination.trim_suffix("_Marker")
	hold_for_shop(false,true)
	switching_vehicle = false
	await fade.fade(veil,0.0,0.5)
	veil.queue_free()

func change_world(region: String, marker: String) -> void:
	if seamless:
		teleport(region,marker)
		return
	var harbor: bool = Campaign.state.world == "City" and region == "Jungle" and marker != "SafeHouse"
	var harbor_return: bool = Campaign.state.world=="Jungle" and region=="City" and marker!="SafeHouse"
	var heat: int = pursuit.local_heat() if pursuit and (harbor or harbor_return) else 0
	Campaign.state.world = region
	Campaign.state.body = "Boat" if harbor else "Car"
	Campaign.state.spawn = ("SafeHouse"+region if marker == "SafeHouse" else marker) + "_Marker"
	Campaign.state.checkpoint = []
	Campaign.save()
	travel_requested.emit(heat)

## Seamless world: fast travel moves the car instead of loading another region.
func teleport(region: String, marker: String) -> void:
	var key := spawn_marker(("SafeHouse"+region if marker == "SafeHouse" else marker) + "_Marker")
	if not world.markers.has(key):
		key = "SafeHouse%s_Marker" % region
	if not world.markers.has(key):
		return
	var pose: Transform3D = world.markers[key][0]
	var harbor: bool = Campaign.state.world == "City" and region == "Jungle" and marker != "SafeHouse"
	var body := "Boat" if harbor else "Car"
	Campaign.state.spawn = key
	safe_pose = pose
	if body != Campaign.state.body:
		Campaign.state.body = body
		replace_driver(pose)
	else:
		car.stop_motion()
		car.respawn_at(Transform3D(pose.basis,pose.origin + Vector3.UP * 0.25))
	locations.suppress_arrival(car.global_position)
	update_region()
	remember()

func update_objectives() -> void:
	for dot in objective_dots:
		if is_instance_valid(dot.node):
			dot.node.queue_free()
	objective_dots.clear()
	for point in mission.targets():
		var sprite := Sprite3D.new()
		sprite.texture = load("res://race/art/%s.png" % ("Demolition" if mission.id.begins_with("Demolition") else "TimeTrial"))
		sprite.pixel_size = 4.5 / sprite.texture.get_width()
		sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		add_child(sprite)
		sprite.position = point + Vector3.UP * 2
		objective_dots.append({"node":sprite,"pos":point,"color":Color.RED,"priority":true})
	hud.map.markers = hud.map.world_markers if mission.id == "" else objective_dots.duplicate()
	if mission.id.begins_with("Rampage"):
		for node in arena.props:
			if is_instance_valid(node) and str(arena.props[node].id) == mission.target + "_Object":
				hud.map.markers.append({"pos":node.global_position,"color":Color.RED,"priority":false})
