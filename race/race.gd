extends Node3D

signal playable
var loaded := false
signal finished(result: Dictionary)
signal result_ready(result: Dictionary)

const Vehicle = preload("res://vehicles/vehicle.tscn")
const World = preload("res://worlds/world.tscn")
const Arena = preload("res://race/combat_arena.gd")
const Route = preload("res://race/race_route.gd")
const Events = preload("res://race/data/events.json")
const FlightVehicles := {"SpecialMissionConvoy":"Apache","SpecialMissionDogfight":"Spitfire","SpecialMissionAC130":"F22"}
const PICKUP_SOUNDS := {"Nitro":"NitroPickUp","Repair":"RepairPickUp","Detonator":"DetonatorPickUp","Ammo":"AmmoPickUp","Cash":"CashPickUp","HiddenPackage":"SpecialPickUp"}

@export var track_id := "StreetLife1"
@export var vehicle_id := "Bullet350"
@export var briefing_seconds := 4.75
@export_group("AI catch-up (Globals)")
@export var rubber_on_waypoints := -22
@export var rubber_off_waypoints := -1
@export var rubber_speed_gain := 25.0
@export var rubber_acceleration_gain := 0.03
var loadout: Dictionary = {}
var custom_track: Dictionary = {}
var event: Dictionary
var world
var arena
var path = Route.new()
var defenses
var finish_axis := Vector3.FORWARD
var cars: Array = []
var states: Array[Dictionary] = []
var player
var elapsed := 0.0
var stage := "briefing"
var observer
var grid
var phase_time := 0.0
var finish_position := Vector3.ZERO
var rank := 1
var finish_order: Array = []
var kills := 0
var pickups: Dictionary = {}
var cash := 0
var collected: Array = []
var result: Dictionary = {}
var paused := false
var countdown_cue := -1
var warning_second := 11
var notice := ""
var notice_time := 0.0
var fallback_spawn := Transform3D.IDENTITY
@onready var hud = $Presentation/HUD

func configure(id: String, car: String, equipment: Dictionary = {}) -> void:
	track_id = id
	vehicle_id = car
	loadout = equipment.duplicate(true)

var quick_start := false
var toolkit_id := ""
var defense
var mission_script

func configure_custom(document: Dictionary, car: String, equipment: Dictionary = {}) -> void:
	custom_track = document.duplicate(true)
	configure("EditorTrack",car,equipment)

func _ready() -> void:
	event = custom_track.get("event",Events.data.get(track_id,{}))
	world = World.instantiate()
	var progressive:=OS.has_feature("web") and is_in_group("online_game")
	if progressive:
		world.process_mode=Node.PROCESS_MODE_PAUSABLE
		process_mode=Node.PROCESS_MODE_DISABLED
		add_child(world)
	await world.build(track_id,custom_track.get("layout",{}),custom_track.get("environment",{}),get_tree() if progressive else null)
	if progressive:
		await get_tree().process_frame
		Online.load_mark("Race grid")
	else: add_child(world)
	arena = Arena.new()
	if event.get("GameMode")=="Defense": arena.weapons=arena.weapons.merged(preload("res://race/defense/arsenal.json").data,true)
	add_child(arena)
	hud.setup(self)
	if event.is_empty() or world.route.size() < 2:
		if progressive: process_mode=Node.PROCESS_MODE_INHERIT
		loaded=true
		playable.emit()
		abort_event("Course data unavailable")
		return
	fallback_spawn = world.spawn_transform()
	finish_position = world.markers.get("FinishLine_Object",[Transform3D(Basis.IDENTITY,world.route[-1])])[0].origin
	path.setup(world.route,finish_position)
	var gate: Transform3D = world.markers.get("FinishLine_Object",[path.sample(path.finish_offset)])[0]
	finish_axis = -gate.basis.z
	if finish_axis.dot(-path.sample(path.finish_offset).basis.z) < 0:
		finish_axis = -finish_axis
	var id := vehicle_id
	var kit := loadout
	if FlightVehicles.has(track_id) or event.Vehicle == "Boat":
		id = FlightVehicles.get(track_id,"SpeedBoat")
		kit = {}
	player = spawn_car(id,0,kit)
	if not toolkit_id.is_empty():
		if toolkit_id!="BRWCoreDefense": mission_script = preload("res://race/toolkit_missions.gd").new()
		player.set_meta("mission_vulnerable",true)
	var enemies := str(event.Enemies).split(",",false)
	var replaced := mini(enemies.size(), Online.races.grid_count()-1) if grid and event.GameMode == "Battle" and toolkit_id.is_empty() else 0
	for i in range(replaced,enemies.size()):
		var rival_id:=enemies[i].strip_edges()
		var driver: Dictionary=event.get("CustomDrivers",{}).get(rival_id,{})
		spawn_car(driver.get("model",rival_id),cars.size(),driver)
	if grid: grid.bind(self)
	arena.register_props(world.props)
	defenses = preload("res://worlds/defenses.gd").new()
	add_child(defenses)
	defenses.setup(world,player,arena)
	defenses.cash_collected.connect(func():
		cash += 1000
		sound("CashPickUp_SFX"))
	defenses.process_mode = Node.PROCESS_MODE_DISABLED
	build_pickups()
	if toolkit_id=="BRWCoreDefense":
		defense=preload("res://race/defense/director.gd").new()
		add_child(defense)
		defense.bind(self)
	preload("res://frontend/debug/pursuit_range.gd").install(self)
	phase_time = briefing_seconds
	if quick_start: start_driving()
	hud.queue_redraw()
	if progressive:
		await get_tree().process_frame
		process_mode=Node.PROCESS_MODE_INHERIT
		Online.load_mark("")
	loaded=true
	playable.emit()

func start_driving() -> void:
	stage = "racing"
	defenses.process_mode = Node.PROCESS_MODE_INHERIT
	for car in cars:
		car.set_grid_locked(false)
		car.driving_enabled = true
	var audio = get_node_or_null("/root/GameAudio")
	if audio: audio.play_song(str(event.Music))

func spawn_car(id: String, index: int, equipment: Dictionary):
	var car = Vehicle.instantiate()
	var slot := index
	if grid:
		if index == 0: slot = Online.races.local_slot()
		elif event.GameMode == "Battle": slot += Online.races.grid_count()-1
		# In target missions the enemies keep their authored start markers.
	var marker := "Player1Start_Object" if slot == 0 else "AI%dStart_Object" % slot
	var fallback := fallback_spawn.translated_local(Vector3(3.2*slot,0,4*slot))
	var pose: Transform3D = world.markers.get(marker,[fallback])[0]
	if grid and index == 0 and slot > 0 and event.GameMode != "Battle":
		pose = fallback
	car.transform = pose
	car.track_flight = true
	car.configure(id,int(equipment.get("skin",0)),index==0)
	car.driving_enabled = false
	add_child(car)
	if not car.dynamics:
		car.position.y += 0.28
	car.set_grid_locked(true)
	if equipment.has("upgrades"):
		var upgrades: Dictionary = equipment.upgrades
		car.apply_upgrades(int(upgrades.get("engine",0)),int(upgrades.get("armor",0)),int(upgrades.get("handling",0)))
	if equipment.has("behavior"):
		car.max_health=equipment.health
		car.health=equipment.health
		car.max_speed=equipment.max_speed
		car.turn_gain=equipment.turn_gain
		car.acceleration_gain=equipment.acceleration_gain
	car.unlimited_health = index == 0 and loadout.get("unlimited_health",false)
	arena.register_vehicle(car,id,equipment)
	cars.append(car)
	var loc: Dictionary = path.locate(car.position)
	states.append({"driver":equipment if index>0 else {},"loc":loc,"dead_for":0.0,"stuck_time":0.0,"stuck_from":car.position,"stuck_offset":loc.offset,"finished":false,
		"previous":car.position, "altitude":maxf(0,car.position.y-loc.position.y),"original_max":car.max_speed,"original_acceleration":car.acceleration_gain,"boost":false})
	car.destroyed.connect(_destroyed.bind(index))
	return car

func build_pickups() -> void:
	for marker: String in world.markers:
		if not marker.ends_with("_PickUp"):
			continue
		var id := marker.trim_suffix("_PickUp")
		if not PICKUP_SOUNDS.has(id):
			continue
		if id == "HiddenPackage" and track_id in loadout.get("collected",[]):
			continue
		for pose: Transform3D in world.markers[marker]:
			var billboard := Sprite3D.new()
			billboard.texture = load("res://race/art/%s.png" % id)
			billboard.pixel_size = 2.6 / billboard.texture.get_width()
			billboard.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			billboard.position = pose.origin
			add_child(billboard)
			pickups[billboard] = id

func _physics_process(delta: float) -> void:
	if (paused and not is_in_group("online_game")) or stage == "results":
		return
	if grid and stage == "briefing" and Online.races.wait_for_grid(): return
	phase_time -= delta
	if notice_time > 0.0:
		notice_time -= delta
	match stage:
		"briefing":
			if phase_time <= 0 or (not grid and not Online.typing and Input.is_action_just_pressed("ui_accept")):
				stage = "countdown"
				phase_time = 3.0
		"countdown":
			var number := ceili(phase_time)
			if number != countdown_cue:
				countdown_cue = number
				sound("CountDown_SFX" if number>0 else "CountDownGo_SFX")
			if phase_time <= 0:
				start_driving()
		"racing":
			tick_race(delta)
		"finished":
			if phase_time <= 0:
				stage = "results"
				hud.show_results()
	hud.queue_redraw()

func tick_race(delta: float) -> void:
	elapsed += delta
	if defense:
		defense.advance(delta)
		if player.health>0:
			arena.player_weapons(player,player.accepts_player_input() and not defense.ui.shopping,delta)
			if player.position.y < -6 or player.position.slide(Vector3.UP).length()>330 or (not defense.ui.shopping and player.accepts_player_input() and Input.is_action_just_pressed("reset_vehicle")):
				reset_car(0,false)
		return
	if event.GameMode != "Battle" and ceili(time_left()) < warning_second and time_left() > 0:
		warning_second = ceili(time_left())
		sound("CountDownWarning_SFX")
	if event.GameMode != "Battle" and time_left() <= 0:
		conclude(false)
		return
	for i in cars.size():
		var car = cars[i]
		var state: Dictionary = states[i]
		if state.finished or (grid and i > 0 and not grid.is_host()):
			continue
		if car.health <= 0:
			if state.dead_for > 0:
				state.dead_for -= delta
				if state.dead_for <= 0:
					reset_car(i,true)
			continue
		var loc: Dictionary = path.locate(car.position,state.loc.index)
		state.loc = loc
		if i > 0:
			update_opponent(i,delta)
		else:
			if car.spec.family == "Planes":
				car.set_flight_lane(loc.position, path.sample(loc.offset + 12.0).basis)
			var can_drive: bool = car.accepts_player_input()
			arena.player_weapons(car,can_drive,delta)
			if can_drive and InputMap.has_action("reset_vehicle") and Input.is_action_just_pressed("reset_vehicle"):
				reset_car(0,false)
			collect_pickups()
		if car.global_position.y < loc.position.y-35.0:
			reset_car(i,false)
		var before: float = (state.previous - finish_position).dot(finish_axis)
		var after: float = (car.position - finish_position).dot(finish_axis)
		state.previous = car.position
		if before < 0.0 and after >= 0.0 and absf(loc.offset - path.finish_offset) < 160.0:
			cross_line(i)
			if stage != "racing":
				return
	if mission_script and (not grid or grid.is_host()): mission_script.update(self,delta)
	rank = race_rank()

func update_opponent(index: int, delta: float) -> void:
	var car = cars[index]
	var state: Dictionary = states[index]
	var offset: float = state.loc.offset
	var tuning: Dictionary=state.driver
	var lookahead := clampf(8.0 + absf(car.speed_mps)*0.40,10,36)*float(tuning.get("lookahead",1.0))
	var ahead: Transform3D = path.sample(offset+lookahead)
	var further: Transform3D = path.sample(offset+lookahead*2)
	var lane := float(tuning.get("lane",clampf((float(index)-2.0)*2.25,-3.0,3.0)))
	var goal := ahead.origin + ahead.basis.x*lane + Vector3.UP*float(state.altitude)
	var angle := ahead.basis.z.angle_to(further.basis.z)
	var behind: int = state.loc.index - states[0].loc.index
	if behind <= rubber_on_waypoints:
		state.boost = true
	elif behind >= rubber_off_waypoints:
		state.boost = false
	if not tuning.get("rubberband",true): state.boost=false
	car.max_speed = float(state.original_max) + (rubber_speed_gain if state.boost else 0.0)
	car.acceleration_gain = float(state.original_acceleration) + (rubber_acceleration_gain if state.boost else 0.0)
	car.set_ai_target(goal,car.max_speed/(1.0+angle*1.3))
	state.stuck_time += delta
	if state.stuck_time >= 2.0:
		if car.position.distance_to(state.stuck_from) < 1.0 or (offset - float(state.stuck_offset) < 1.5 and absf(car.speed_mps) < 3.0):
			var nearest_index := 0
			var nearest_distance := INF
			for n in path.points.size():
				var distance: float = path.points[n].distance_squared_to(car.global_position)
				if distance < nearest_distance:
					nearest_distance = distance
					nearest_index = n
			state.loc = path.locate(path.points[nearest_index], nearest_index)
			state.loc.offset = path.lengths[nearest_index]
			reset_car(index,false)
		state.stuck_from = car.position
		state.stuck_offset = state.loc.offset
		state.stuck_time = 0.0
	if elapsed < float(tuning.get("fire_delay",3.5)) or opponent_behavior(index)=="RaceOnly":
		return
	var attack := false
	var pursuing := false
	var humans: Array = observer.human_targets() if observer else [player]
	var friendly: String=tuning.get("friendly_fire","Inherit")
	var friendly_on: bool=event.AIFriendlyFire=="TRUE" if friendly=="Inherit" else friendly=="On"
	var targets: Array = cars.duplicate() if friendly_on else []
	var fire_range:=float(tuning.get("fire_range",250.0))
	var aim_cone:=sin(deg_to_rad(float(tuning.get("aim_cone",17.46))))
	for driver in humans:
		if not targets.has(driver): targets.append(driver)
	var nearest_human = null
	var nearest_range := INF
	for driver in humans:
		var range_sq: float = car.global_position.distance_squared_to(driver.global_position)
		if range_sq < nearest_range:
			nearest_human = driver
			nearest_range = range_sq
	for other in targets:
		if other == car or other.health <= 0 or not other.visible: continue
		var relative: Vector3 = car.to_local(other.global_position)
		if relative.length_squared() > fire_range*fire_range:
			continue
		var aim := relative.normalized()
		if absf(aim.x) <= aim_cone and absf(aim.y) < aim_cone+0.02:
			attack = attack or aim.z < 0
			pursuing = pursuing or aim.z > 0
	# update_tank interpolates turret yaw by 5% per Director frame. Update_Autobot
	# aims the whole visual model, independently of its route-following chassis.
	if car.model_id in ["Tank","Autobot"] and nearest_human!=null:
		var vector: Vector3=car.to_local(nearest_human.global_position)
		var desired_yaw:=atan2(-vector.x,-vector.z)
		var visual: Node3D=car.get_node("Visual")
		var turret_range:=float(tuning.get("fire_range",100.0))
		attack=nearest_range<=turret_range*turret_range
		if car.model_id=="Tank":
			var aim:=lerp_angle(float(state.get("turret",0)),desired_yaw,1.0-pow(0.95,32.0*delta))
			state.turret=aim
			visual.aim_tank(aim)
			for slot in arena.rigs[car]:
				if slot.assembly: slot.assembly.rotation.y=aim
			attack=attack and absf(angle_difference(aim,desired_yaw))<=asin(0.2)
		else:
			visual.rotation.y=desired_yaw
			visual.rotation.x=atan2(vector.y,Vector2(vector.x,vector.z).length())
	var rear: bool = arena.rigs[car][1].id in ["MineDeployer","GrenadeDeployer"]
	arena.step_weapon(car,0,attack,delta)
	arena.step_weapon(car,1,pursuing if rear else attack,delta,nearest_human if car.model_id in ["Tank","Autobot"] else null)
	for extra in range(2,arena.rigs[car].size()):
		arena.step_weapon(car,extra,nearest_human != null,delta,nearest_human)

func opponent_behavior(index: int) -> String:
	var choice: String=states[index].driver.get("behavior","Inherit")
	return event.get("EnemyBehavior","") if choice=="Inherit" else choice

func collect_pickups() -> void:
	for node in pickups.keys():
		if node.position.distance_squared_to(player.position) >= 9.0:
			continue
		if not arena.world_sync or arena.world_sync.claim_pickup(node):
			collect_one_pickup(node)

func collect_one_pickup(node: Node3D) -> void:
	if not pickups.has(node):
		return
	var id: String = pickups[node]
	match id:
		"Nitro": player.add_boost(5.5)
		"Repair": player.repair()
		"Ammo": arena.refill(player,true)
		"Cash": cash += 1000
		"Detonator": preload("res://roam/detonator.gd").activate(self,world,arena,player,hud,"Detonator",node.position)
		"HiddenPackage": collected.append(track_id)
	notice = "+$1,000" if id == "Cash" else id.capitalize()
	notice_time = 1.3
	sound(PICKUP_SOUNDS[id]+"_SFX")
	pickups.erase(node)
	node.queue_free()

func reset_car(index: int, revived: bool) -> void:
	var car = cars[index]
	var state: Dictionary = states[index]
	var pose: Transform3D = fallback_spawn.translated_local(Vector3(4*(Online.races.local_slot() if grid else 0),0,0)) if defense else path.sample(state.loc.offset)
	pose.origin.y += 0.45 + float(state.altitude)
	if revived:
		car.repair()
		arena.refill(car)
		car.visible = true
		car.driving_enabled = true
	car.respawn_at(pose)
	state.previous = car.position

func _destroyed(index: int) -> void:
	if grid and index > 0 and not grid.is_host(): return
	if stage != "racing" and not (grid and index > 0 and stage in ["finished","results"]):
		return
	var car = cars[index]
	if index == 0:
		arena.leave_br5_view(car)
		if toolkit_id=="BRWEscapePlan":
			arena.show_explosion(car.global_position,8,"ExplosionLarge_SFX")
			preload("res://worlds/wreckage.gd").spawn(self,car.global_position,"car",car)
			car.hide()
			conclude(false)
			return
		preload("res://vehicles/wreck_sequence.gd").start(self,car,arena,reset_car.bind(index,true))
		return
	arena.show_explosion(car.position,8,"ExplosionLarge_SFX")
	arena.set_gun_sound(car,"",false)
	preload("res://worlds/wreckage.gd").spawn(self,car.global_position,"car",car)
	car.visible = false
	kills += 1
	if toolkit_id=="BRWCanyon":
		rank=1
		conclude(true)
		return
	if event.GameMode != "Destroy" and opponent_behavior(index)!="BattleNoRespawn":
		states[index].dead_for = states[index].driver.get("respawn_delay",3.25)
	elif event.GameMode=="Destroy" and kills >= cars.size()-1:
		conclude(true)

func cross_line(index: int) -> void:
	states[index].finished = true
	finish_order.append(index)
	cars[index].begin_finish_braking()
	if toolkit_id=="BRWCanyon" and index>0:
		rank=2
		conclude(false)
	elif event.GameMode == "Destroy":
		conclude(false)
	elif grid:
		grid.crossed(index)
	elif index == 0:
		rank = finish_order.size()
		conclude(event.GameMode=="Trial" or rank==1)

func race_rank() -> int:
	var position_rank := 1
	for i in range(1,cars.size()):
		if states[i].finished or float(states[i].loc.offset) > float(states[0].loc.offset):
			position_rank += 1
	return position_rank + (grid.ahead(states[0].loc.offset) if grid else 0)

func competitor_count() -> int:
	return cars.size() + (grid.members.size()-1 if grid else 0)

func time_left() -> float:
	return maxf(0,float(event.get("Target",0))*0.001 - elapsed)

func conclude(won: bool) -> void:
	if stage != "racing":
		return
	arena.leave_br5_view(player)
	if grid and grid.is_host() and event.GameMode == "Destroy":
		Online.broadcast_world("grid_objective",{"won":won,"kills":kills})
	result = {"track_id":track_id,"won":won,"prestige":won and elapsed*1000 <= float(event.PrestigeTarget),
		"time_ms":roundi(elapsed*1000),"rank":rank,"cash":cash if won else 0,"kills":kills,"collected":collected.duplicate(),"aborted":false}
	for car in cars:
		if grid and car != player: continue
		car.begin_finish_braking()
		arena.set_gun_sound(car,"",false)
	if has_node("WreckSequence"):
		$WreckSequence.restore_clock()
		$WreckSequence.queue_free()
	stage = "finished"
	if defense:
		defense.ui.refresh()
	result_ready.emit(result)
	defenses.process_mode = Node.PROCESS_MODE_DISABLED
	phase_time = 3.0
	sound("Finished_SFX")

func abort_event(reason := "", retry := false) -> void:
	if has_node("WreckSequence"):
		$WreckSequence.restore_clock()
		$WreckSequence.queue_free()
	result = {"track_id":track_id,"won":false,"prestige":false,"time_ms":roundi(elapsed*1000),"rank":rank,
		"cash":0,"kills":kills,"collected":collected.duplicate(),"aborted":true,"retry":retry}
	if reason.is_empty():
		finished.emit(result)
	else:
		notice = reason
		stage = "results"
		hud.show_results()

func _unhandled_input(event_input: InputEvent) -> void:
	var online = get_node_or_null("/root/Online")
	if online and online.typing: return
	if event_input.is_action_pressed("pause") and stage not in ["results","finished"]:
		get_viewport().set_input_as_handled()
		set_pause(not paused)

func set_pause(value: bool) -> void:
	if value and is_instance_valid(player):
		arena.leave_br5_view(player)
		arena.orbital.cancel_targeting()
		arena.modifiers.crosshair.hide()
		player.release_mouse()
	if value and has_node("WreckSequence"):
		$WreckSequence.restore_clock()
	paused = value
	if value:
		arena.set_gun_sound(player,"",false)
	if is_in_group("online_game"):
		player.set_meta("input_suspended",value)
		hud.show_pause(value)
		return
	for child in get_children():
		if child != $Presentation:
			child.process_mode = Node.PROCESS_MODE_DISABLED if paused else Node.PROCESS_MODE_INHERIT
	defenses.process_mode = Node.PROCESS_MODE_INHERIT if not paused and stage == "racing" else Node.PROCESS_MODE_DISABLED
	hud.show_pause(paused)

func sound(id: String) -> void:
	var audio = get_node_or_null("/root/GameAudio")
	if audio:
		audio.sfx(id)
