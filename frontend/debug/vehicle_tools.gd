extends RefCounted

var tool
var mounts := preload("res://frontend/debug/mounted_weapons.gd").new()

func vehicle(ui) -> void:
	var car = tool.car
	var names: Array = Campaign.models.keys()
	names.sort()
	ui.pick("Vehicle",names,car.model_id,swap)
	var skins: Array = []
	for i in range(1,5):
		if car.spec.textures.has("skin%d" % i): skins.append(str(i))
	ui.pick("Livery",skins,str(car.skin if car.skin else car.spec.get("skin",1)),func(value): swap(car.model_id,int(value)))
	ui.button("Repair and refill",func(): car.repair(); tool.game.arena.refill(car,true); tool.refresh())
	ui.button("Stop vehicle",car.stop_motion)
	ui.vector("Position",car.global_position,tool.pointer.teleport)
	ui.button("Teleport to pointer",tool.pointer.tool_mode.bind("Teleport vehicle"))
	ui.button("Drag car on terrain",tool.pointer.tool_mode.bind("Drag vehicle"))
	ui.heading("Handling")
	for field in [["Max speed (m/s)","max_speed",1,800,1],["Acceleration gain","acceleration_gain",0.001,2,0.001],
		["Steering gain","turn_gain",0.01,12,0.01],["Health limit","max_health",1,1000000,1],["Health","health",1,car.max_health,1]]:
		ui.number(field[0],car.get(field[1]),field[2],field[3],field[4],
			set_car_value.bind(car,field[1]))
	for f in [["Mass (kg)","mass",1,30000,10],["Grip","grip",0.001,8,0.001],["Drift grip","driftgrip",0.001,8,0.001],
		["Drag","drag",0,0.9,0.001],["Brake gain","brakegain",0.001,2,0.001],["Spring strength","strength",0.01,40,0.01],
		["Damping","damping",0,2,0.01],["Surface friction","friction",0,3,0.01],["Restitution","restitution",0,1,0.01]]:
		if car.spec.has(f[1]):
			ui.number(f[0],car.spec[f[1]],f[2],f[3],f[4],set_data.bind(car.spec,f[1]))

func camera(ui) -> void:
	var car = tool.car
	if car.chase_camera:
		ui.pick("Camera preset",["Default","Hood","Far","Cinematic"],car.chase_camera.preset,func(value): car.chase_camera.set_preset(value); tool.refresh())
		ui.vector("Chase offset",car.chase_camera.offset,func(v): car.chase_camera.offset=v)
		ui.number("Camera pitch",car.chase_camera.pitch,-80,45,1,func(v): car.chase_camera.pitch=v)

		var cam = car.chase_camera
		for row in [["Position follow speed","position_rate",100],["Rotation follow speed","rotation_rate",100],["Driving FOV","base_fov",150],["Boost FOV","boost_fov",150]]:
			ui.number(row[0],cam.get(row[1]),0.1,row[2],0.1,func(v): cam.set(row[1],v))
		var config := ConfigFile.new()
		config.load("user://camera_slots.cfg")
		for i in range(1,4):
			var key := str(i)
			ui.button("Save camera "+key,func():
				for field in ["preset","offset","pitch","position_rate","rotation_rate","base_fov","boost_fov"]:
					config.set_value(key,field,cam.get(field))
				config.save("user://camera_slots.cfg")
				tool.refresh())
			if config.has_section(key):
				ui.button("Load camera "+key,func():
					for field in config.get_section_keys(key): cam.set(field,config.get_value(key,field))
					cam.reset_follow()
					tool.refresh())

func swap(id: String, skin := 0) -> void:
	var car = tool.car
	var arena = tool.game.arena
	var pose: Transform3D = car.global_transform
	var kit := Campaign.loadout(id)
	if skin > 0: kit.skin = skin
	# Release the old weapon actors before Visual replaces their FBX parents.
	if arena.rigs.has(car):
		arena.set_gun_sound(car,"",false)
		for slot in arena.rigs[car]:
			if is_instance_valid(slot.assembly): slot.assembly.free()
		arena.rigs[car] = []
	car.configure(id,int(kit.skin),true)
	car.respawn_at(pose)
	arena.register_vehicle(car,id,kit)
	if tool.hub and id in Campaign.garage_cars():
		Campaign.state.car = id
		Campaign.state.body = "Car"
		Campaign.setup_for(id).skin = int(kit.skin)
		Campaign.save()
	tool.refresh()

func weapons(ui) -> void:
	var car = tool.car
	var arena = tool.game.arena
	var slot: Dictionary=mounts.draw(ui,tool)
	if slot.is_empty(): return
	# Installed copies keep tuning scoped to this gun on this vehicle.
	slot.data = slot.data.duplicate(true)
	if slot.data.has("designation"):
		ui.heading(slot.data.name)
		cooldown_control(ui,slot,50.0)
		ui.number("Maximum path (m)",slot.data.path_length,5,500,1,set_data.bind(slot.data,"path_length"))
		ui.number("Targeting range (m)",slot.data.range,1,500,1,set_data.bind(slot.data,"range"))
		if slot.id == "Gunship":
			ui.number("Damage per round",slot.data.damage,1,500,1,set_data.bind(slot.data,"damage"))
			return
		if slot.id == "Bomber":
			ui.number("Bomb damage",slot.data.blast_damage,1,500,1,set_data.bind(slot.data,"blast_damage"))
			return
		ui.color("Strike colour",Color.from_string(slot.data.color,Color.DEEP_SKY_BLUE),func(c): slot.data.color=c.to_html(false))
		ui.number("Beam width multiplier",slot.data.thickness,0.2,5.0,0.1,set_data.bind(slot.data,"thickness"))
		ui.number("Visible blast radius (m)",slot.data.visual_radius,4,125,1,set_data.bind(slot.data,"visual_radius"))
		for field in [["Impact radius (m)","outer_radius"],["Impact damage","blast_damage"],["Beam damage / second","sustain_damage"]]:
			ui.number(field[0],slot.data[field[1]],1,500,1,set_data.bind(slot.data,field[1]))
		return
	ui.heading(str(slot.data.get("name",slot.id)))
	if preload("res://race/mount_layout.gd").special(slot.id):
		cooldown_control(ui,slot,preload("res://race/br5hd/source_rules.json").data.SpecialWeapons[slot.data.br5].coolDown)
	else:
		ui.number("Rounds remaining",slot.ammo,0,9999,1,func(v): slot.ammo=v)
		ui.number("Clips remaining",slot.clips,0,99,1,func(v): slot.clips=int(v))
		ui.number("Magazine size",slot.capacity,1,9999,1,func(v): slot.capacity=int(v); slot.data.ammo=int(v))
	for key: String in slot.data:
		if key in ["name","ammo","cost","special_cooldown"]: continue
		var value = slot.data[key]
		if value is float or value is int:
			ui.number(key.capitalize(),float(value),0.001,10000,0.01,set_data.bind(slot.data,key))
		elif value is Array and value.size() == 2:
			for j in 2:
				ui.number(key.capitalize()+(" min" if j==0 else " max"),value[j],0,10000,0.1,
					set_range.bind(slot.data[key],j))
	if slot.id!="NitroBoost":
		var mods: Dictionary=slot.data.get("mods",{})
		slot.data["mods"]=mods
		ui.heading("Impact modifiers")
		ui.check("Explosive impacts",mods.get("blast",false),func(v): mods.blast=v)
		ui.number("Fire damage / sec (3 sec)",mods.get("burn",0),0,1000,1,set_data.bind(mods,"burn"))
		ui.number("Knockback (m/s)",mods.get("knockback",0),0,60,1,set_data.bind(mods,"knockback"))
		ui.number("Electrical stun (sec)",mods.get("electric",0),0,6,0.25,set_data.bind(mods,"electric"))
		if slot.channel!="secondary" and slot.id!="Laser":
			ui.number("Ricochets per shot",mods.get("ricochets",0),0,8,1,set_data.bind(mods,"ricochets"))
			ui.number("Max rounds on charged release",mods.get("charge",0),0,24,1,set_data.bind(mods,"charge"))
	ui.button("Refill all mounts",func(): arena.refill(car,true); tool.refresh())

func cooldown_control(ui, slot: Dictionary, default_seconds: float) -> void:
	ui.number("Cooldown (seconds)",slot.data.get("special_cooldown",default_seconds),1,300,1,
		set_cooldown.bind(slot,default_seconds))

func set_cooldown(value: float, slot: Dictionary, default_seconds: float) -> void:
	var previous:=float(slot.data.get("special_cooldown",default_seconds))
	slot.data.special_cooldown=value
	if slot.get("rearm",0.0)>0:
		slot.rearm=maxf(float(slot.get("active",0.0)),float(slot.rearm)+value-previous)

func set_car_value(value: float, car, key: String) -> void:
	car.set(key,value)
	car.health = minf(car.health,car.max_health)

func set_data(value: float, data: Dictionary, key: String) -> void:
	data[key] = value

func set_range(value: float, pair: Array, index: int) -> void:
	pair[index] = value
	if index == 0: pair[1] = maxf(value,pair[1])
	else: pair[0] = minf(value,pair[0])
