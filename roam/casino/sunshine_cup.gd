extends RefCounted
## The Sunshine Cup: three laps of Burnin' Rubber 1's Sunshine City, the island joined to the casino.
## The race runs on its own copy of the track (worlds/layouts/Br1Sunshine.json, written by
## tools/br1/convert_sunshine.py) like every other event, and is entered from the lay-by on the
## casino causeway (CasinoSunshine_Marker). A win pays PRIZE plus any cash picked up on the way.

const PRIZE := 50000
const LAYOUT := "res://worlds/layouts/Br1Sunshine.json"

static func document() -> Dictionary:
	var layout: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(LAYOUT))
	return {
		"event": {
			"TrackName": "Br1Sunshine", "Title": "Sunshine Cup", "GameMode": "Battle", "Vehicle": "Car",
			"Goal": "Burnin' Rubber's very first track, rebuilt next to the casino. Three laps through Sunshine City. Finish first!",
			"Enemies": "Sunstorm3, ViceV803, PhaserGti3", "EnemyBehavior": "Battle", "AIFriendlyFire": "TRUE",
			"Interface": "Weapons, Position, Keys, Speedometer, Timer",
			"Target": 300000, "PrestigeTarget": 150000, "PrizeMoney": PRIZE, "Ticket": "", "Rewards": "",
			"Music": "Br1Sunshine_Music", "Requirement": "", "StartEvents": "", "EndEvents": "", "Reference": "",
		},
		# BR1's own fog colour (SunshineData: rgb(253,240,206)), pushed out for the port's longer view
		"environment": {"region": "City", "sky": "SkyboxCitySunny", "color": [253, 240, 206], "fog": [150.0, 800.0]},
		"layout": layout,
	}

## Pays out a won race (the race scene's result_ready).
static func pay(result: Dictionary) -> void:
	if not result.get("won", false) or result.get("aborted", false):
		return
	Campaign.state.money = int(Campaign.state.money) + PRIZE + int(result.get("cash", 0))
	Campaign.save()
