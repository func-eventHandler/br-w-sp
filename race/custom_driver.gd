extends RefCounted

const Catalog := preload("res://vehicles/vehicle_catalog.gd")
const WEAPONS := preload("res://race/data/weapons.json")
const LOADOUTS := preload("res://race/data/loadouts.json")
# Inspector label, minimum, maximum and step. These limits also apply to imported tracks.
const NUMBERS := {
	"skin":["Livery",1,4,1], "health":["Health",1,100000,1],
	"max_speed":["Top speed (m/s)",1,500,0.5],"acceleration_gain":["Acceleration gain",0.001,3,0.001],
	"turn_gain":["Steering gain",0.01,12,0.01],
	"primary_clips":["Primary spare clips",0,99,1],"secondary_clips":["Secondary spare clips",0,99,1],
	"fire_delay":["Start firing after (s)",0,120,0.1],"fire_range":["Attack range (m)",1,1500,1],
	"aim_cone":["Forward firing cone (degrees)",2,85,1],
	"lane":["Lane offset (m)",-12,12,0.25],"lookahead":["Steering lookahead multiplier",0.2,4,0.05],
	"respawn_delay":["Respawn delay (s)",0.1,90,0.1]}
const BEHAVIORS := ["Inherit","Battle","BattleNoRespawn","RaceOnly"]

static func preset(model: String) -> Dictionary:
	var spec := Catalog.resolve(model)
	var kit: Dictionary=LOADOUTS.data.get(model,LOADOUTS.data.Default)
	return {"model":model,"skin":1,"health":float(spec.get("health",100)),
		"max_speed":float(spec.maxspeed),"acceleration_gain":float(spec.accgain),"turn_gain":float(spec.turngain),
		"primary":kit.primary,"secondary":kit.secondary,"primary_clips":kit.get("primary_clips",1),
		"secondary_clips":kit.get("secondary_clips",1),"behavior":"Inherit","fire_delay":3.5,"fire_range":250,
		"aim_cone":17.5,"lane":0.0,"lookahead":1.0,"respawn_delay":3.25,"rubberband":true,"friendly_fire":"Inherit",
		"unlimited_primary":false,"unlimited_secondary":false}

static func validate(definitions: Variant) -> String:
	if not definitions is Dictionary or definitions.size()>12: return "A track supports up to 12 custom drivers."
	Catalog.read_tables()
	for id in definitions:
		if not id is String or not id.begins_with("CustomAI") or not id.trim_prefix("CustomAI").is_valid_int(): return "Invalid custom driver ID."
		var row=definitions[id]
		if not row is Dictionary or not Catalog.models.has(row.get("model","")): return "Unknown custom driver vehicle."
		var defaults:=preset(row.model)
		for key in defaults:
			if not row.has(key): return "Missing custom driver field "+key
		for key in row:
			if not defaults.has(key): return "Unknown custom driver field "+key
			if NUMBERS.has(key):
				var value=row[key]
				var limits:Array=NUMBERS[key]
				if not (value is float or value is int) or not is_finite(float(value)) or value<limits[1] or value>limits[2]: return "Invalid custom driver "+key
				if key in ["skin","primary_clips","secondary_clips"] and value!=int(value): return "Expected a whole number for "+key
		if row.behavior not in BEHAVIORS or row.friendly_fire not in ["Inherit","On","Off"]: return "Unknown driver behaviour."
		for key in ["rubberband","unlimited_primary","unlimited_secondary"]:
			if not row[key] is bool: return "Invalid custom driver switch."
		for key in ["primary","secondary"]:
			var weapon=row[key]
			if weapon!="None" and weapon not in choices_for(key): return "Invalid "+key+" weapon."
	return ""

static func choices_for(slot: String) -> Array:
	var ids := ["None"]
	var shop: Dictionary=preload("res://campaign/data/weapon_shop.json").data
	for id: String in WEAPONS.data:
		if WEAPONS.data[id].has("toolkit_slot"): continue
		if shop.get(id,{}).get("slot","primary" if id.begins_with("AC130") else "secondary")==slot: ids.append(id)
	return ids
