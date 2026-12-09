extends RefCounted

const CAMPAIGN := preload("res://race/defense/waves.json")
const SHOP := Vector3(-17,0,10)
const SKIP := Vector3(17,0,10)
const SHOP_RADIUS := 8.0
const SKIP_RADIUS := 7.5
const CARDINALS := [Vector3.FORWARD,Vector3.RIGHT,Vector3.BACK,Vector3.LEFT]
const RESEARCH := preload("res://race/defense/research.json")
static var VEHICLES: Dictionary=RESEARCH.data.fleet
static var TREE: Dictionary=RESEARCH.data.weapons
const SPECIALS := {"BR5_Taurus":"Gunship","BR5_Scud":"BR5_MobileRedeemer"}
# Permanent base research and its prerequisite. Building a pad opens its research line.
const FIELD_RESEARCH := {"Sentry servos":["gun",460],"Sentry overdrive":["Sentry servos",990],"SAM guidance":["sam",590],"Heavy interceptors":["SAM guidance",1150],"Field logistics":["",420]}

static func researched(driver: Dictionary) -> Dictionary:
	var owned: Dictionary=driver.get("weapons",{}).duplicate()
	# Also recover the path from an existing session checkpoint.
	for channel in ["primary","secondary"]:
		var id:=str(driver[channel])
		while id!="" and TREE.has(id):
			owned[id]=true
			id=TREE[id].parent
	return owned

const STATS := ["engine","handling","armor","primary"]
const STAT_NAMES := ["Engine","Handling","Armor","Primary reserve"]

static func course() -> Dictionary:
	return {"event":{"Title":"Core Defense","Goal":"Defend the reactor. Collect salvage, upgrade at the depot and rally in the green ring to skip the break. Survive Blackout on wave 100 to unlock endless waves.","Music":"BackFire_Music","Vehicle":"Car","GameMode":"Defense","Interface":"Weapons Speedometer Keys","Enemies":"","Ticket":"","PrizeMoney":0,"PrestigeTarget":0,"Target":0},"environment":{"region":"Desert","sky":"SkyboxMountainsSunny","color":[158,153,138],"fog":[180,680]},"layout":{"tiles":[],"route":[[0,0,22],[0,0,-185]],"markers":{"Player1Start_Object":[[0,0.5,23,0,0,0,1]]}}}

static func plan(wave: int, drivers: int) -> Dictionary:
	var source: Dictionary=CAMPAIGN.data.waves[mini(wave-1,99) if wave<=100 else 80+posmod(wave-101,20)]
	var roster: Array=[]
	for group in source.groups:
		var copies:=int(group.count) if group.elite else ceili(int(group.count)*(1.0+0.38*(drivers-1)))
		for i in copies: roster.append([group.unit,group.elite])
	return {"name":str(source.name) if wave<=100 else "Endless · "+str(source.name),"roster":roster,"lanes":int(source.directions),"interval":0.5*maxf(0.65,float(source.interval)/(1.0+0.1*(drivers-1)))}

static func fresh_driver() -> Dictionary:
	return {"car":"Nissan","cars":{"Nissan":[0,0,0,0]},"primary":"Machine gun","secondary":"None","revision":0}

static func options(driver: Dictionary,base: Dictionary) -> Dictionary:
	var items:={}
	var owned:=researched(driver)
	for node in TREE:
		var parent:String=TREE[node].parent
		if driver.primary!=node and (owned.has(node) or owned.has(parent)):
			items[node]=["Primary",0 if owned.has(node) else int(TREE[node].cost)]
	var upgrades: Array=driver.cars[driver.car]
	for i in STATS.size():
		if int(upgrades[i])<10: items[STAT_NAMES[i]]=["Garage",80+int(upgrades[i])*85]
	for id in VEHICLES:
		if id!=driver.car and (driver.cars.has(id) or driver.cars.has(VEHICLES[id].parent)): items["Drive "+id]=["Garage",0 if driver.cars.has(id) else int(VEHICLES[id].cost)]
	if base.hp<base.max_hp: items["Repair core (+400)"]=["Base",150]
	items["Reinforce core (+300 HP)"]=["Base",340+int(base.armor)*240]
	if base.gun<5: items["Core turret Mk %d"%(int(base.gun)+1)]=["Base",2400+int(base.gun)*1800]
	if base.gun>0:
		items["Expand core magazine"]=["Base",450+int(base.mag)*200]
		if base.ammo<magazine(base): items["Restock core shells"]=["Base",160]
	if base.sites.size()<8:
		items["Build ground sentry"]=["Support",240]
		items["Build air-only SAM"]=["Support",320]
	var tech: Dictionary=base.get("research",{})
	for id in FIELD_RESEARCH:
		var parent:String=FIELD_RESEARCH[id][0]
		if not tech.has(id) and (parent=="" or tech.has(parent)):
			items[id]=["Support",FIELD_RESEARCH[id][1]]
	items["Resupply team"]=["Support",55 if tech.has("Field logistics") else 95]
	return items

static func magazine(base: Dictionary) -> int:
	return 120+int(base.mag)*90

static func loadout(driver: Dictionary) -> Dictionary:
	var stats: Array=driver.cars[driver.car]
	return {"primary":TREE[driver.primary].model,"secondary":SPECIALS.get(driver.car,"None"),"primary_clips":4+int(stats[3]),"secondary_clips":0,"skin":1}

static func apply_car(race,driver: Dictionary) -> void:
	var car=race.player
	var current_health: float=car.health/car.max_health
	var fresh: bool=car.vehicle_id!=driver.car
	var old_ammo: Dictionary={}
	var special_wait:Dictionary=car.get_meta("defense_special_wait",{})
	for previous in race.arena.rigs.get(car,[]):
		if previous.id in SPECIALS.values(): special_wait[previous.id]=previous.rearm
	car.set_meta("defense_special_wait",special_wait)
	if not fresh:
		for old in race.arena.rigs.get(car,[]):
			old_ammo[old.channel]=[old.id,old.ammo,old.clips,old.max_clips,old.rearm,old.get("reload_left",0.0),old.cooldown]
	if fresh:
		for slot in race.arena.rigs.get(car,[]):
			if is_instance_valid(slot.assembly): slot.assembly.free()
		race.arena.rigs[car]=[]
		car.configure(driver.car,1,true)
	var stats: Array=driver.cars[driver.car]
	car.apply_upgrades(int(stats[0])*2,int(stats[2]),int(stats[1]))
	# Mission tiers give each branch a predictable baseline; native wheelbase, mass
	# and suspension still distinguish the individual chassis.
	var chassis:Dictionary=VEHICLES[driver.car]
	var tier:=int(chassis.tier)
	var armored:bool=chassis.branch=="Armored"
	var fast:bool=chassis.branch=="Sports"
	car.max_speed=53.0+tier*(5.2 if fast else 3.25)+int(stats[0])*1.5
	car.acceleration_gain=0.024+tier*(0.003 if fast else 0.002)+int(stats[0])*0.0015
	car.turn_gain=1.05+tier*(0.085 if chassis.branch=="Mini" else 0.045)+int(stats[1])*0.055
	car.max_health=140+tier*(105 if armored else 42)+int(stats[2])*50
	car.health=car.max_health if fresh else clampf(current_health,0,1)*car.max_health
	race.loadout=loadout(driver)
	race.arena.register_vehicle(car,driver.car,race.loadout)
	race.vehicle_id=driver.car
	for i in 2:
		var slot: Dictionary=race.arena.rigs[car][i]
		if special_wait.has(slot.id): slot.rearm=special_wait[slot.id]
		if is_instance_valid(slot.assembly) and is_instance_valid(slot.assembly.carried_missile): slot.assembly.carried_missile.visible=slot.rearm<=0
		var last: Array=old_ammo.get(slot.channel,[])
		if not last.is_empty() and last[0]==slot.id:
			slot.ammo=minf(last[1],slot.capacity)
			slot.clips=clampi(int(last[2])+int(slot.max_clips)-int(last[3]),0,int(slot.max_clips))
			slot.rearm=last[4]
			slot.reload_left=last[5]
			slot.cooldown=last[6]
