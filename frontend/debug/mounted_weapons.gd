extends RefCounted

const Layout := preload("res://race/mount_layout.gd")
var selected := ""
var sockets := []
var layout := {}
var builtins := {}
var rows_by_mount := {}

func read(car, slots: Array) -> void:
	sockets.clear()
	rows_by_mount.clear()
	layout.clear()
	builtins.clear()
	var rig=car.get_node("Visual").rig
	for key in Layout.SOCKETS:
		if Layout.dummy(rig,key,car.vehicle_id.begins_with("BR5_")): sockets.append(key)
	var legacy := {}
	for slot in slots:
		if slot.id=="None": continue
		if slot.socket!="":
			layout[slot.socket]=slot.id
			rows_by_mount[slot.socket]=slot
		else: legacy[slot.channel]=slot.id
	var inferred:=Layout.current(legacy,sockets) if layout.is_empty() else {}
	layout.merge(inferred)
	for slot in slots:
		if slot.socket!="" or slot.id=="None": continue
		var inferred_socket=inferred.find_key(slot.id)
		if inferred_socket!=null and not rows_by_mount.has(inferred_socket):
			rows_by_mount[inferred_socket]=slot
		else:
			builtins[slot.channel]=slot.id
			rows_by_mount[slot.channel]=slot

func caption(key: String) -> String:
	return Layout.SOCKET_NAMES.get(key,key.capitalize())

func draw(ui, tool) -> Dictionary:
	var arena=tool.game.arena
	var car=tool.car
	read(car,arena.rigs[car])
	var mounts:=sockets.duplicate()
	if mounts.is_empty(): mounts.append_array(["primary","secondary"])
	for key in builtins:
		if key not in mounts: mounts.append(key)
	ui.heading("Weapon mounts")
	for key in mounts:
		var physical: bool=key in sockets
		var seat:=Layout.occupant(layout,key) if physical else str(key)
		var current:=str(layout.get(seat,"None") if physical else builtins.get(key,"None"))
		var choices:={"Empty":"None"}
		for id: String in arena.weapons:
			if id=="None": continue
			if physical:
				if not Layout.allowed(id,key,sockets): continue
			elif id in Layout.SUPPORT: continue
			elif Layout.channel(id)!=("secondary" if key=="secondary" else "primary"): continue
			var data: Dictionary=arena.weapons[id]
			var name_text:=str(data.get("name",id))
			choices[name_text if not choices.has(name_text) else id]=id
		var names:=choices.keys()
		names.sort_custom(func(a,b): return str(a).naturalnocasecmp_to(str(b))<0)
		names.erase("Empty")
		names.push_front("Empty")
		var title=choices.find_key(current)
		var choice=ui.pick(caption(key),names,str(title) if title!=null else "Empty",func(text): install(tool,key,choices[text]))
		for i in names.size():
			var weapon_id: String=choices[names[i]]
			if weapon_id!="None": choice.get_popup().set_item_tooltip(i,"V - roof special" if Layout.special(weapon_id) else Layout.channel(weapon_id).capitalize()+" fire")
		choice.tooltip_text="Rocket pods occupy both side mounts." if key in [Layout.LEFT,Layout.RIGHT] else caption(key)
	if rows_by_mount.is_empty(): return {}
	var targets := {}
	for key in mounts:
		if rows_by_mount.has(key): targets[caption(key)+" / "+str(rows_by_mount[key].data.get("name",rows_by_mount[key].id))]=key
	if selected not in targets.values(): selected=targets.values()[0]
	ui.heading("Tune installed weapon")
	ui.pick("Mount",targets.keys(),targets.find_key(selected),func(title): selected=targets[title]; tool.refresh())
	return rows_by_mount[selected]

func install(tool, key: String, id: String) -> void:
	var arena=tool.game.arena
	var car=tool.car
	read(car,arena.rigs[car])
	var previous:=rows_by_mount.duplicate()
	if key in sockets:
		if id=="None": layout.erase(Layout.occupant(layout,key))
		else: Layout.place(layout,id,key,sockets)
		selected=Layout.occupant(layout,key)
	else:
		if id=="None": builtins.erase(key)
		else: builtins[key]=id
		selected=key
	var kit := Campaign.loadout(car.model_id)
	for slot in arena.rigs[car]:
		if slot.id!="None":
			kit[slot.channel+"_clips"]=slot.max_clips
			kit["unlimited_"+slot.channel]=slot.earned_unlimited
	Layout.store(kit,layout,builtins)
	arena.register_vehicle(car,car.model_id,kit)
	for slot in arena.rigs[car]:
		var old=previous.get(slot.socket if slot.socket!="" else slot.channel)
		if old==null or old.id!=slot.id: continue
		for field in ["data","ammo","capacity","clips","max_clips","unlimited","earned_unlimited","cooldown","rearm"]:
			if old.has(field): slot[field]=old[field]
	if tool.hub and not car.has_meta("minigame") and Campaign.state.get("cheat_save",false):
		Layout.store(Campaign.setup_for(car.model_id),layout,builtins)
		Campaign.save()
	tool.refresh()
