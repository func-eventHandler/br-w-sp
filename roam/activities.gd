extends Node

signal message(text: String)
signal updated
var id := ""
var seconds := 0.0
var score := 0
var goal := 0
var target := ""
var points: Array[Vector3] = []
var region
var player

func begin(key: String) -> bool:
	if not id.is_empty() or not Campaign.events.has(key):
		return false
	var info: Dictionary = Campaign.events[key]
	id = key
	seconds = float(info.Target) / 1000
	score = 0
	target = ""
	points.clear()
	if key.begins_with("Rampage"):
		var values := str(info.Enemies).split(",")
		goal = values[0].to_int()
		target = values[1].strip_edges()
	else:
		var index := 1
		while region.markers.has("%s%d_Marker" % [key,index]):
			points.append(region.markers["%s%d_Marker" % [key,index]][0].origin)
			index += 1
		goal = points.size()
	GameAudio.sfx("TrialStart_SFX")
	message.emit(Campaign.text_for(key + "Goal"))
	updated.emit()
	return true

func targets() -> Array[Vector3]:
	if id.begins_with("TimeTrial") and not points.is_empty():
		return [points[0]]
	return points

func _physics_process(delta: float) -> void:
	if id.is_empty() or not is_instance_valid(player):
		return
	seconds -= delta
	if seconds <= 0:
		finish(false)
		return
	for point in targets():
		if player.global_position.distance_to(point) < 9:
			points.erase(point)
			GameAudio.sfx("DemolitionMarker_SFX" if id.begins_with("Demolition") else "TimeTrialMarker_SFX")
			advance()
			break

func destroyed(object: String) -> void:
	if id.begins_with("Rampage") and object.trim_suffix("_Object").to_lower() == target.to_lower():
		advance()

func advance() -> void:
	score += 1
	if score >= goal:
		finish(true)
	else:
		updated.emit()

func finish(won: bool) -> void:
	if won:
		Campaign.state.money += int(Campaign.events[id].PrizeMoney)
		Campaign.add_unique(Campaign.state.activities,id)
		Campaign.save()
	GameAudio.sfx("TrialSucces_SFX" if won else "TrialFailure_SFX")
	message.emit(Campaign.text_for(id + ("Succes" if won else "Defeat")))
	id = ""
	points.clear()
	updated.emit()

