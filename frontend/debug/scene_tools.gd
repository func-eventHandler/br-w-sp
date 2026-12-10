extends RefCounted

var tool
var marker := ""
var opponent := 1
var practice_model := "Bullet350"
var practice_weapon := "MachineGun"

func environment(ui) -> void:
	var game = tool.game
	var env: Environment = game.world.get_viewport().world_3d.environment
	if env:
		ui.check("Fog",env.fog_enabled,func(on): env.fog_enabled=on)
		ui.color("Fog colour",env.fog_light_color,func(v): env.fog_light_color=v)
		ui.number("Fog starts (m)",env.fog_depth_begin,0,9000,1,func(v): env.fog_depth_begin=minf(v,env.fog_depth_end-1))
		ui.number("Fog ends (m)",env.fog_depth_end,1,10000,1,func(v): env.fog_depth_end=maxf(v,env.fog_depth_begin+1))
		ui.number("Fog density",env.fog_density,0,1,0.01,func(v): env.fog_density=v)
		ui.color("Ambient colour",env.ambient_light_color,func(v): env.ambient_light_color=v)
		ui.number("Ambient energy",env.ambient_light_energy,0,8,0.05,func(v): env.ambient_light_energy=v)
	var sun := game.world.find_children("*","DirectionalLight3D",true,false) as Array
	if not sun.is_empty():
		ui.number("Sun elevation",sun[0].rotation_degrees.x,-90,90,1,func(v): sun[0].rotation_degrees.x=v)
		ui.number("Sun bearing",sun[0].rotation_degrees.y,-180,180,1,func(v): sun[0].rotation_degrees.y=v)
		ui.number("Sun energy",sun[0].light_energy,0,8,0.05,func(v): sun[0].light_energy=v)
	ui.check("Bloom",Campaign.state.settings.get("bloom",false),func(v):
		Campaign.state.settings.bloom=v
		Campaign.apply_settings()
		Campaign.save())
	ui.heading("Travel")
	var locations: Array = game.world.markers.keys()
	locations.sort()
	if not locations.is_empty():
		if not marker in locations: marker = locations[0]
		ui.pick("Marker",locations,marker,func(id): marker=id)
		ui.button("Teleport to marker",func():
			var pose: Transform3D = game.world.markers[marker][0]
			tool.car.respawn_at(pose.translated(Vector3.UP*0.35))
			if tool.hub: game.locations.suppress_arrival(tool.car.global_position))
	if tool.hub:
		ui.pick("Go to region",["City","Desert","Snow","Jungle","Industrial"],Campaign.state.world,
			func(region): game.change_world(region,"SafeHouse"); tool.close())
		ui.number("Traffic speed (m/s)",game.traffic.cruising_speed,0,150,0.5,func(v): game.traffic.cruising_speed=v)
		ui.number("Traffic range (m)",game.traffic.visible_range,20,1500,5,func(v): game.traffic.visible_range=v)
		if game.casino:
			ui.button("Casino sign: fire the Redeemer now",func(): game.casino.sign_show.launch(); tool.close())
	if is_instance_valid(game.defenses):
		ui.check("Turret targeting",game.defenses.is_physics_processing(),func(on): game.defenses.set_physics_process(on))

func props(ui) -> void:
	var pointer = tool.pointer
	var catalog := []
	for file in ResourceLoader.list_directory("res://worlds/geometry"):
		if file.ends_with("_Object.glb"): catalog.append(file.get_basename())
	catalog.sort()
	if not catalog.is_empty():
		if not pointer.prop_id in catalog: pointer.prop_id="BarrelExplosive_Object" if "BarrelExplosive_Object" in catalog else catalog[0]
		ui.pick("Object",catalog,pointer.prop_id,func(id): pointer.prop_id=id)
	ui.button("Place at pointer",pointer.tool_mode.bind("Place prop"))
	ui.button("Select placed prop",pointer.tool_mode.bind("Select prop"))
	var target: Node3D = pointer.selected
	if not is_instance_valid(target): return
	var id := str(target.get_meta("object_id"))
	ui.heading(id.trim_suffix("_Object"))
	ui.vector("Prop position",target.global_position,func(v): target.global_position=v; target.reset_physics_interpolation())
	ui.number("Yaw (degrees)",target.rotation_degrees.y,-180,180,1,func(v): target.rotation_degrees.y=v)
	var data: Dictionary = tool.game.arena.props.get(target,{})
	if not data.is_empty():
		ui.number("Hit points",data.health,1,100000,1,func(v): data.health=v)
	if target is RigidBody3D:
		ui.check("Pin in place",target.freeze,func(v): target.freeze=v)
		ui.number("Mass (kg)",target.mass,0.1,100000,1,func(v): target.mass=v)
		ui.number("Gravity scale",target.gravity_scale,-10,35,0.1,func(v): target.gravity_scale=v)
		ui.number("Linear damping",target.linear_damp,0,100,0.1,func(v): target.linear_damp=v)
	ui.button("Duplicate alongside",func(): pointer.spawn(id,target.global_transform.translated_local(Vector3(3,0,0))))
	ui.button("Remove selected prop",pointer.remove_selected)

func pursuit_spawner(ui) -> void:
	ui.heading("Pursuit AI spawner")
	var models:Array=Campaign.models.keys()
	models.sort()
	var weapons:Array=tool.game.arena.weapons.keys()
	weapons.sort()
	ui.pick("Chassis",models,practice_model,func(id): practice_model=id)
	ui.pick("Weapon",weapons,practice_weapon,func(id): practice_weapon=id)
	ui.button("Spawn pursuer",func(): tool.game.get_node("PracticePursuit").request(practice_model,practice_weapon))
	ui.button("Clear spawned pursuers",func(): tool.game.get_node("PracticePursuit").clear_request())

func race(ui) -> void:
	var game = tool.game
	if tool.hub:
		var choices := ["Select a track"]
		choices.append_array(preload("res://race/toolkit_missions.gd").IDS)
		choices.append_array(Campaign.events.keys())
		ui.pick("Launch race",choices,choices[0],func(id):
			if id == choices[0]: return
			var app = game.get_parent()
			tool.close()
			app.start_race.call_deferred(id,true))
		pursuit_spawner(ui)
		return
	if is_instance_valid(game.defense):
		ui.button("Core Defense controls",func(): tool.tabs.select(3); tool.tabs.item_selected.emit(3))
		return
	pursuit_spawner(ui)
	ui.heading(str(game.event.Title))
	ui.check("Guide aircraft along course",Campaign.cheat("guided_flight",false),set_flag.bind("guided_flight"))
	game.event = game.event.duplicate(true)
	ui.pick("Objective",["Battle","Destroy","Trial"],str(game.event.GameMode),func(v): game.event.GameMode=v)
	ui.number("Time limit (s)",game.event.Target*0.001,1,7200,1,func(v): game.event.Target=int(v*1000))
	ui.number("Prestige time (s)",game.event.PrestigeTarget*0.001,1,7200,1,func(v): game.event.PrestigeTarget=int(v*1000))
	ui.number("Elapsed (s)",game.elapsed,0,7200,1,func(v): game.elapsed=v)
	ui.check("Opponent friendly fire",game.event.AIFriendlyFire=="TRUE",func(v): game.event.AIFriendlyFire="TRUE" if v else "FALSE")
	ui.number("Catch-up start (points)",game.rubber_on_waypoints,-250,-1,1,func(v): game.rubber_on_waypoints=int(v))
	ui.number("Catch-up end (points)",game.rubber_off_waypoints,-249,20,1,func(v): game.rubber_off_waypoints=int(v))
	ui.number("Catch-up speed gain",game.rubber_speed_gain,0,200,1,func(v): game.rubber_speed_gain=v)
	ui.number("Catch-up acceleration",game.rubber_acceleration_gain,0,1,0.001,func(v): game.rubber_acceleration_gain=v)
	if game.cars.size() > 1:
		var names := []
		for i in range(1,game.cars.size()): names.append("%d  %s" % [i,game.cars[i].vehicle_id])
		opponent = clampi(opponent,1,names.size())
		ui.pick("Opponent",names,names[opponent-1],func(v): opponent=names.find(v)+1; tool.refresh())
		var ai = game.cars[opponent]
		ui.check("Hold opponent in place",ai.grid_locked,ai.set_grid_locked)
		ui.number("AI top speed",game.states[opponent].original_max,1,450,1,func(v): game.states[opponent].original_max=v)
		ui.number("AI acceleration",game.states[opponent].original_acceleration,0.001,1,0.001,func(v): game.states[opponent].original_acceleration=v)
		ui.button("Recover opponent",func(): game.reset_car(opponent,true))
	if game.stage == "racing":
		ui.button("Finish with a win",func(): game.conclude(true); tool.close())
		ui.button("Finish with a loss",func(): game.conclude(false); tool.close())

func core_defense(ui) -> void:
	var director=tool.game.defense
	if not director: return
	ui.heading("Wave %d   /   %d salvage"%[director.state.wave,director.state.bank])
	if not director.host():
		ui.heading("The party host controls waves and team salvage.")
		return
	var amount=ui.number("Salvage to add",1000,1,1000000,1,func(_v): pass)
	ui.button("Add team salvage",func():
		director.state.bank+=int(amount.value)
		director.dirty=true
		tool.refresh())
	var count=ui.number("Waves to skip",1,1,100,1,func(_v): pass)
	ui.button("Skip waves",func():
		director.skip_waves(int(count.value))
		tool.refresh())

func cheats(ui) -> void:
	for item in [["On-demand nitro (N)","infinite_nitro",true],["Infinite ammunition","infinite_ammo",true],
		["Invulnerability","infinite_health",true],["Wreck slow motion","wreck_slowmo",true]]:
		ui.check(item[0],Campaign.cheat(item[1],item[2]),set_flag.bind(item[1]))
	ui.number("Wallet ($)",Campaign.state.money,0,9999999999,1000,func(v): Campaign.state.money=int(v); Campaign.save())
	var online = tool.get_node_or_null("/root/Online")
	if not online or not online.enabled:
		ui.number("Simulation speed",Engine.time_scale,0.05,3,0.05,func(v): Engine.time_scale=v)
		ui.button("Restore normal speed",func(): Engine.time_scale=1; tool.refresh())
	ui.button("Wreck player",func():
		set_flag(false,"infinite_health")
		tool.car.take_damage(tool.car.health+1)
		tool.close())
	ui.button("Apply 20% damage",func(): tool.car.take_damage(tool.car.max_health*0.2); tool.refresh())

func experimental(ui) -> void:
	ui.check("Police pursuits and wanted stars",Campaign.cheat("wanted_pursuits",true),set_flag.bind("wanted_pursuits"))
	ui.check("Use new weapon shop",Campaign.cheat("mount_shop",true),set_flag.bind("mount_shop"))
	ui.check("Aircraft mouse steering",Campaign.cheat("mouse_flight"),set_flag.bind("mouse_flight"))
	var axes = ui.pick("Plane A/D controls", ["Yaw","Roll"], "Roll" if Campaign.cheat("flight_keys_roll") else "Yaw",
		func(value): set_flag(value=="Roll","flight_keys_roll"))
	axes.tooltip_text="Yaw uses mouse left/right to roll. Roll uses mouse left/right to yaw. Mouse up/down controls pitch in both layouts."
	for item in [["Aircraft glass cockpit","flight_cockpit"],["Chase camera follows chassis pitch and roll","chassis_camera"],["Mouse aim for primary turret","mouse_aim"],["Hitcounters","hitcounters"]]:
		ui.check(item[0],Campaign.cheat(item[1]),set_flag.bind(item[1]))
	var orbit=ui.check("Orbit chase camera",Campaign.cheat("orbit_camera"),set_flag.bind("orbit_camera"))
	orbit.tooltip_text="Move the mouse to orbit. Enable mouse aim to steer the primary weapon as well."

func set_flag(on: bool, key: String) -> void:
	Campaign.state.debug_flags[key]=on
	if key == "mouse_aim": tool.refresh.call_deferred()
	if key == "infinite_ammo":
		for slot in tool.game.arena.rigs[tool.car]: slot.unlimited=on
	if key == "infinite_health":
		var upgrades: Dictionary = Campaign.setup_for(tool.car.model_id).get("upgrades",{})
		tool.car.apply_upgrades(upgrades.get("engine",0),upgrades.get("armor",0),upgrades.get("handling",0))
		tool.car.repair()
	Campaign.save()
