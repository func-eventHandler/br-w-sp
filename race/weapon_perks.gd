extends RefCounted

const TABLE := preload("res://race/data/weapon_perks.json")
const WEAPONS := preload("res://race/data/weapons.json")
const MAX_SLOTS := 3
const CRATE_PRICE := 5000
const ODDS := {"Common":44,"Uncommon":28,"Rare":15,"Epic":8,"Legendary":4,"Mythic":1}
const COLORS := {"Common":"c4ccd1","Uncommon":"86cf89","Rare":"83b6fd","Epic":"c896ff","Legendary":"ffcb75","Mythic":"ff8da7"}
const AUTOMATIC := ["MachineGun","DualMachineGun","MiniGun","DualMiniGun","BR5_MachineGun","BR5_MiniGun"]
const IMPACT := ["Laser","FlameThrower","BR5_RailGun","BR5_Laser","BR5_FlameThrower"]

static func compatible(id: String, weapon: String) -> bool:
	if not TABLE.data.has(id) or not WEAPONS.data.has(weapon) or weapon=="None": return false
	var rule: Dictionary=TABLE.data[id]
	if rule.has("weapon"): return rule.weapon==weapon
	match rule.group:
		"all": return true
		"automatic": return weapon in AUTOMATIC
		"impact": return weapon in AUTOMATIC or weapon in IMPACT
		"bankable": return weapon in AUTOMATIC and not weapon.begins_with("BR5_")
		"special": return preload("res://race/mount_layout.gd").special(weapon)
		"ordnance": return weapon in ["RocketPod","MainGun","GrenadeLauncher","MineDeployer","GrenadeDeployer","AirstrikeLauncher"]
	return false

static func roll() -> String:
	var ticket:=randi_range(1,100)
	for tier: String in ODDS:
		ticket-=int(ODDS[tier])
		if ticket<=0:
			var pool:=TABLE.data.keys().filter(func(key): return TABLE.data[key].rarity==tier)
			return str(pool.pick_random())
	return ""

static func buy_crate() -> String:
	if Campaign.state.money<CRATE_PRICE: return ""
	var perk:=roll()
	var stock: Dictionary=Campaign.state.perk_inventory
	var count:=int(stock.get(perk,0))
	stock[perk]=count+1
	Campaign.state.money-=CRATE_PRICE
	Campaign.save()
	if not Campaign.save_error.is_empty():
		Campaign.state.money+=CRATE_PRICE
		if count==0: stock.erase(perk)
		else: stock[perk]=count
		return ""
	return perk

static func available(stock: Dictionary, equipped: Array, id: String) -> int:
	return int(stock.get(id,0))-equipped.filter(func(row): return row.perk==id).size()

static func can_equip(stock: Dictionary, equipped: Array, socket: String, weapon: String, perk: String) -> bool:
	if socket.is_empty() or equipped.size()>=MAX_SLOTS or not compatible(perk,weapon) or available(stock,equipped,perk)<=0: return false
	return not equipped.any(func(row): return row.socket==socket and row.perk==perk)

static func tune(base: Dictionary, weapon: String, socket: String, rows: Array) -> Dictionary:
	var result:=base
	for entry in rows.slice(0,MAX_SLOTS):
		if not entry is Dictionary or entry.get("socket")!=socket or entry.get("weapon")!=weapon: continue
		var id:=str(entry.get("perk",""))
		if not compatible(id,weapon): continue
		if is_same(base,result): result=base.duplicate(true)
		var rule: Dictionary=TABLE.data[id]
		if rule.has("magazine"): result.ammo=maxi(1,roundi(result.ammo*rule.magazine))
		if rule.has("rate"):
			result.rof*=rule.rate
			result.tuned_rate=true
		for field: String in rule.get("scale",{}): result[field]*=rule.scale[field]
		if rule.has("settings"): result.merge(rule.settings,true)
		if id in ["wide_payload","skip_fuse","fault_line"]:
			if not result.has("projectile_perks"): result.projectile_perks=[]
			result.projectile_perks.append(id)
		if rule.has("mods"): result.mods=result.get("mods",{}).merged(rule.mods,true)
		if rule.has("pickup_repair"): result.pickup_repair=rule.pickup_repair
		if rule.rarity=="Mythic": result[id]=true
	return result
