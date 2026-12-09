extends RefCounted

const SOCKETS := ["PrimaryWeapon1","SecondaryWeapon1","SecondaryWeapon2","SecondaryWeapon3","SecondaryWeapon4","FrontWeapon2","TopWeapon1","TopWeapon2","LeftWeapon2","LeftWeapon3","RightWeapon2","RightWeapon3"]
const SOCKET_NAMES := {"PrimaryWeapon1":"Hood","SecondaryWeapon1":"Roof","SecondaryWeapon2":"Rear","SecondaryWeapon3":"Left side","SecondaryWeapon4":"Right side","FrontWeapon2": "Hood 2", "TopWeapon1": "Roof rack 1", "TopWeapon2": "Roof rack 2", "LeftWeapon2": "Left 2", "LeftWeapon3": "Left 3", "RightWeapon2": "Right 2", "RightWeapon3": "Right 3"}
const CHANNELS := ["primary","secondary","primary2","primary3"]
const REAR := "SecondaryWeapon2"
const LEFT := "SecondaryWeapon3"
const RIGHT := "SecondaryWeapon4"
const DEPLOYERS := ["MineDeployer","GrenadeDeployer","NitroBoost"]
const STOCK := preload("res://campaign/data/weapon_shop.json")
const WEAPONS := preload("res://race/data/weapons.json")

const SUPPORT := ["OrbitalStrikeCannon","Gunship","Bomber"]
const ROOF := "SecondaryWeapon1"

# Some original prefabs name their first rack without a trailing 1.
static func dummy(rig: Node, socket: String, br5 := false) -> Node3D:
	if not rig or (not br5 and SOCKETS.find(socket)>=5): return null
	var found=rig.find_child("*"+socket+"_Dummy",true,false)
	if found or not br5: return found
	var alias: String={"SecondaryWeapon2":"RearWeapon","SecondaryWeapon3":"LeftWeapon","SecondaryWeapon4":"RightWeapon","TopWeapon1":"TopWeapon"}.get(socket,"")
	return rig.find_child("*"+alias+"_Dummy",true,false) if alias!="" else null

static func special(id: String) -> bool:
	return id in SUPPORT or preload("res://race/br5hd/source_rules.json").data.SpecialWeapons.has(id.trim_prefix("BR5_")) and id.begins_with("BR5_")

# Early saves allowed support dishes on a side mount. Relocate one to the roof,
# retaining the displaced gun on its former owner's socket when possible.
static func normalized(original: Dictionary) -> Dictionary:
	var layout:=original.duplicate()
	for socket in SOCKETS:
		var id=str(layout.get(socket,""))
		if socket==ROOF or id not in SUPPORT: continue
		layout.erase(socket)
		var roof:=str(layout.get(ROOF,""))
		if roof.is_empty(): layout[ROOF]=id
		elif not special(roof) and allowed(roof,socket,SOCKETS):
			layout[socket]=roof
			layout[ROOF]=id
	return layout

static func channel(id: String) -> String:
	return str(WEAPONS.data.get(id,{}).get("toolkit_slot",STOCK.data.get(id,{}).get("slot","primary" if id.begins_with("AC130AutoGun") else "secondary")))

static func allowed(id: String, socket: String, available: Array) -> bool:
	if not socket in available: return false
	if id in SUPPORT: return socket==ROOF
	if id.begins_with("BR5_"):
		var loc: Array=preload("res://race/br5hd/source_rules.json").data.Weapons[id.trim_prefix("BR5_")].location
		if loc==["special"]: return socket=="SecondaryWeapon1"
		if loc==["rear"]: return socket==REAR
	if id=="RocketPod": return socket in [LEFT,RIGHT] and LEFT in available and RIGHT in available
	return socket==REAR if id in DEPLOYERS else socket!=REAR

static func occupant(layout: Dictionary, socket: String) -> String:
	if socket==RIGHT and layout.get(LEFT)=="RocketPod": return LEFT
	return socket

static func place(layout: Dictionary, id: String, socket: String, available: Array) -> void:
	if not allowed(id,socket,available): return
	layout.erase(occupant(layout,socket))
	if id=="RocketPod":
		layout.erase(RIGHT)
		socket=LEFT
	layout[socket]=id

static func current(kit: Dictionary, available: Array) -> Dictionary:
	if kit.get("mount_layout") is Dictionary: return normalized(kit.mount_layout)
	var layout := {}
	for key in ["primary","secondary"]:
		var id := str(kit.get(key,"None"))
		if id=="None": continue
		var preferred := "PrimaryWeapon1" if key=="primary" else "SecondaryWeapon1"
		if id in DEPLOYERS: preferred=REAR
		if id=="RocketPod": preferred=LEFT
		for socket in [preferred]+available:
			if allowed(id,socket,available) and not layout.has(occupant(layout,socket)):
				place(layout,id,socket,available)
				break
	return layout

static func slots(layout: Dictionary, builtins := {}) -> Array:
	var result := [{"id":"None","channel":"primary","socket":""},{"id":"None","channel":"secondary","socket":""}]
	for socket: String in SOCKETS:
		var id := str(layout.get(socket,"None"))
		if not WEAPONS.data.has(id) or not allowed(id,socket,SOCKETS) or occupant(layout,socket)!=socket: continue
		var key := channel(id)
		var row := {"id":id,"channel":key,"socket":socket}
		var index := 0 if key=="primary" else 1
		if result[index].id=="None": result[index]=row
		else: result.append(row)
	for key: String in CHANNELS:
		var id:=str(builtins.get(key,"None"))
		if not WEAPONS.data.has(id) or id=="None": continue
		var row:={"channel":key,"id":id,"socket":""}
		var i:=0 if key=="primary" else 1
		if key in ["primary","secondary"] and result[i].id=="None": result[i]=row
		else: result.append(row)
	return result

static func store(kit: Dictionary, layout: Dictionary, builtins := {}) -> void:
	var rows := slots(layout,builtins)
	if builtins.is_empty(): kit.erase("builtin_weapons")
	else: kit.builtin_weapons=builtins.duplicate()
	kit.primary=rows[0].id
	kit.secondary=rows[1].id
	kit.mount_layout=layout.duplicate()

static func price_delta(before: Dictionary, after: Dictionary) -> int:
	if Campaign.shop_is_free("WeaponShop"): return 0
	# Moving an installed weapon costs nothing. Each additional physical copy is charged once.
	var owned := before.values()
	var total := 0
	for id in after.values():
		if id in owned: owned.erase(id)
		else: total += int(STOCK.data.get(id,{}).get("price",0))
	return total
