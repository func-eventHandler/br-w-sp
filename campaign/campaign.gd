extends Node

signal settings_changed

const BUILD := preload("res://campaign/build_settings.tres")
const SAVE := "user://campaign_v1.json"
## Special missions added to the original thirteen. They pay out and keep a record, but stay out of
## state.specials, whose count drives the statistics, a trophy and unlimited ammo.
const EXTRA_MISSIONS := ["SpecialMissionSunshine"]
const REGION_KEYS := {"Desert":"SpecialMissionBridge", "Snow":"SpecialMissionTunnel", "Jungle":"SpecialMissionDock"}
const UPGRADE_PRICES := {"engine":10000, "armor":10000, "handling":10000, "primary":15000, "secondary":25000}
const PAINT_PRICES := [5000, 10000, 15000, 25000]
const CARS := ["Tank", "Taxi", "Rebel", "Bullet350", "ViceV80", "Fennek", "Hound", "PetiteXs", "PhaserGti", "Police", "Rally7", "BigTruck", "Sunstorm", "MonsterTruck", "Autobot"]
const BONUS_CARS := ["Nissan","Eclipse","AudiR8","Corvette","FordGT","Porsche","AstonMartin"]

func garage_cars() -> Array:
	return state.cars + BONUS_CARS + models.keys().filter(func(id): return models[id].get("br5",false))

var state: Dictionary
var events: Dictionary
var words: Dictionary
var variants: Dictionary
var models: Dictionary
var weapon_shop: Dictionary
var has_save := false
var playing := false
var save_error := ""

func _ready() -> void:
	words = read_table("res://campaign/data/text.json")
	weapon_shop = read_table("res://campaign/data/weapon_shop.json")
	variants = read_table("res://vehicles/data/variants.json")
	models = read_table("res://vehicles/data/models.json")
	events = read_table("res://race/data/events.json")
	state = defaults()
	for path in [SAVE, SAVE + ".bak"]:
		var stored = read_table(path)
		if stored.get("version") == 1 and typeof(stored.get("cars")) == TYPE_ARRAY:
			state.merge(stored, true)
			has_save = true
			break
	apply_settings()

func read_table(path: String) -> Dictionary:
	if FileAccess.file_exists(path):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			return parsed
	return {}

func defaults() -> Dictionary:
	return {"version":1, "money":BUILD.starting_money, "world":BUILD.starting_region, "car":BUILD.starting_car,
		"cars":Array(BUILD.starting_cars), "tickets":[], "wins":[], "specials":[],
		"prestige":[], "packages":[], "collected":[], "activities":[], "landmarks":[],
		"cheat_save":false, "debug_flags":{}, "garage":{}, "perk_inventory":{}, "records":{}, "spawn":BUILD.starting_marker, "checkpoint":[],
		"body":"Car", "kills":0, "wrecks":0, "seconds":0.0, "settings":{"music":true,"sound":true,"msaa":0,"bloom":false,"effects":"medium"},
		"daily_date":"", "daily_result":"", "welcome":true}

func start_new(cheats := false) -> void:
	var settings: Dictionary = state.settings
	state = defaults()
	state.settings = settings
	if cheats:
		unlock_debug_campaign()
	playing = true
	save()

func cheat(key: String, fallback := false) -> bool:
	return bool(state.get("debug_flags",{}).get(key,fallback)) if state.get("cheat_save",false) else fallback

func unlock_debug_campaign() -> void:
	state.cheat_save = true
	state.money = 2000000000
	state.cars = CARS.duplicate()
	for id: String in events:
		var ticket := str(events[id].get("Ticket",""))
		if ticket.begins_with("Ticket"):
			add_unique(state.tickets,ticket)
			add_unique(state.wins,id)
			add_unique(state.collected,ticket)
			add_unique(state.prestige,id)
			add_unique(state.packages,id)
		elif id == "BossEnd" or (id.begins_with("SpecialMission") and not id in EXTRA_MISSIONS):
			add_unique(state.specials,id)
		elif id.begins_with("TimeTrial") or id.begins_with("Demolition") or id.begins_with("Rampage"):
			add_unique(state.activities,id)
	state.debug_flags = {"infinite_ammo":true,"infinite_nitro":true,"infinite_health":true,"wreck_slowmo":true}
	for id: String in state.cars:
		var kit := setup_for(id)
		var caps: Dictionary = variants.get(id.to_lower(),{}).get("upgrades",{})
		for stat in caps:
			kit.upgrades[stat] = int(caps[stat][1])

func save() -> void:
	var temp := SAVE + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		save_error = "Could not open the campaign save."
		push_error(save_error)
		return
	file.store_string(JSON.stringify(state, "\t"))
	file.flush()
	var err := file.get_error()
	file.close()
	if err == OK and FileAccess.file_exists(SAVE):
		err = DirAccess.copy_absolute(SAVE, SAVE + ".bak")
	if err == OK:
		err = DirAccess.rename_absolute(temp, SAVE)
	save_error = "" if err == OK else "Could not save campaign (%s)." % error_string(err)
	if err == OK:
		has_save = true
	else:
		push_error(save_error)

func apply_settings() -> void:
	GameAudio.effects_enabled = state.settings.sound
	GameAudio.music_enabled = state.settings.music and state.settings.sound
	get_viewport().scaling_3d_scale=clampf(float(state.settings.get("render_scale",1.0)),0.5,3.0)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if state.settings.get("vsync",true) else DisplayServer.VSYNC_DISABLED)
	get_viewport().msaa_3d = int(state.settings.msaa) as Viewport.MSAA
	settings_changed.emit()

func text_for(key: String, fallback: String = "") -> String:
	return words.get(key, fallback if fallback != "" else key.capitalize())

func add_unique(list: Array, id: String) -> void:
	if id != "" and not id in list:
		list.append(id)

func setup_for(id: String) -> Dictionary:
	var variant: Dictionary = variants.get(id.to_lower(), {})
	if not state.garage.has(id):
		var setup: Dictionary = variant.get("weapons", {}).duplicate(true)
		setup.skin = int(variant.get("skin", 1))
		setup.upgrades = {}
		for key in variant.get("upgrades", {}):
			setup.upgrades[key] = int(variant.upgrades[key][0])
		state.garage[id] = setup
	return state.garage[id]

func loadout(id: String) -> Dictionary:
	var setup := setup_for(id).duplicate(true)
	setup.collected = state.packages.duplicate()
	for slot in ["primary", "secondary"]:
		setup[slot + "_clips"] = setup.upgrades.get(slot, 1)
	setup.unlimited_primary = cheat("infinite_ammo",state.wins.size() >= 36)
	setup.unlimited_health = cheat("infinite_health",count_prefix(state.collected,"NuclearDetonator") >= 12)
	setup.unlimited_secondary = cheat("infinite_ammo",state.specials.size() >= 13)
	return setup

func statistics() -> Array:
	var elapsed := int(state.seconds)
	var duration := "%dh%02dm%02ds" % [elapsed/3600,(elapsed/60)%60,elapsed%60]
	return ["$%d" % state.money,duration,"%d/36" % state.wins.size(),"%d/13" % state.specials.size(),
		state.wrecks,state.kills,"%d/15" % state.cars.size(),"%d/36" % state.packages.size(),
		"%d/8" % count_prefix(state.activities,"TimeTrial"),"%d/7" % count_prefix(state.activities,"Rampage"),
		"%d/7" % count_prefix(state.activities,"Demolition"),"%d/15" % count_prefix(state.collected,"NuclearDetonator"),
		"%d/5" % state.landmarks.size()]

func trophies() -> Array:
	return [state.wins.size() >= 36,state.specials.size() >= 13,state.cars.size() >= 15,
		state.packages.size() >= 36,state.money - maxi(0,int(state.get("casino_net",0))) >= 1000000000]

func region_open(id: String) -> bool:
	return not REGION_KEYS.has(id) or REGION_KEYS[id] in state.specials

func day_event() -> String:
	var order := [16,22,12,19,8,24,18,15,21,13,4,5,3,30,27,1,29,23,7,14,10,9,2,20,26,11,31,17,25,6,28]
	return "DailyChallenge%d" % order[int(Time.get_date_dict_from_system().day)-1]

func requirement(id: String) -> int:
	if id == "BossEnd":
		return 36
	return str(events.get(id, {}).get("Requirement", 0)).to_int()

func allowed(id: String) -> bool:
	if not events.has(id) or state.wins.size() < requirement(id):
		return false
	var ticket := str(events[id].get("Ticket", ""))
	if ticket.begins_with("Ticket"):
		return ticket in state.tickets
	var previous := {"SpecialMissionCoastGuard":"SpecialMissionSpeedBoat", "SpecialMissionStealth":"SpecialMissionCoastGuard", "SpecialMissionDogfight":"SpecialMissionConvoy", "SpecialMissionAC130":"SpecialMissionDogfight"}
	return not previous.has(id) or previous[id] in state.specials

func complete(result: Dictionary) -> void:
	var id := str(result.track_id)
	for item in result.get("collected", []):
		add_unique(state.packages, str(item))
	state.kills += int(result.get("kills", 0))
	if result.get("won", false) and not result.get("aborted", false):
		var row: Dictionary = events[id]
		var daily := id.begins_with("DailyChallenge")
		var first_daily: bool = state.daily_date != Time.get_date_string_from_system()
		if not daily or first_daily:
			state.money += int(row.PrizeMoney) + int(result.get("cash", 0))
		if daily:
			state.daily_date = Time.get_date_string_from_system()
			state.daily_result = result.time_ms
		elif str(row.get("Ticket", "")).begins_with("Ticket"):
			add_unique(state.wins, id)
		elif not id in EXTRA_MISSIONS:
			add_unique(state.specials, id)
		if result.get("prestige", false):
			add_unique(state.prestige, id)
		var reward := str(row.get("Rewards", ""))
		if reward in CARS:
			add_unique(state.cars, reward)
		state.records[id] = mini(int(result.time_ms), int(state.records.get(id, 2147483647)))
	save()

func _process(delta: float) -> void:
	if playing:
		state.seconds += delta


# The completion totals in the GOTY statistics include the Docks. These cheat
# thresholds in [M] Generic Handlers still use the earlier four-region counts.
func count_prefix(items: Array, prefix: String) -> int:
	var count := 0
	for id: String in items:
		if id.begins_with(prefix):
			count += 1
	return count

func shop_is_free(kind: String) -> bool:
	match kind:
		"WeaponShop": return count_prefix(state.activities,"Demolition") >= 4
		"TuneShop": return count_prefix(state.activities,"TimeTrial") >= 5
		"SprayShop": return count_prefix(state.activities,"Rampage") >= 4
	return false
