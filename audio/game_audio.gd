extends Node

const MUSIC_LEVEL_DB := -12.0
var music := AudioStreamPlayer.new()
var strike_gains := {}
var music_gain := 1.0
var effects_enabled := true:
	set(value):
		effects_enabled = value
		var bus := AudioServer.get_bus_index("Effects")
		if bus >= 0:
			AudioServer.set_bus_mute(bus,not value)
var music_enabled := true:
	set(value):
		music_enabled = value
		var bus := AudioServer.get_bus_index("Music")
		if bus >= 0:
			AudioServer.set_bus_mute(bus,not value)
		music.stream_paused = not value or music_gain <= 0.0
var cycling := false
var event_music := ""
var requested_song := ""
var menu_song := false
var resume_track := ""
var resume_offset := 0.0
var station: Array[String] = []
var sample_paths := {}
var track := ""

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	music.bus = &"Music"
	get_tree().node_added.connect(_route_audio)
	add_child(music)
	music.volume_db = MUSIC_LEVEL_DB
	for path in ResourceLoader.list_directory("res://audio/music"):
		if path.ends_with(".mp3"):
			station.append(path.get_basename())
	station.sort()
	for file in ResourceLoader.list_directory("res://audio/sfx"):
		if file.ends_with(".ogg"):
			sample_paths[file.get_basename().to_lower()] = "res://audio/sfx/"+file
	music.finished.connect(_track_finished)

func play_menu_music() -> void:
	if not menu_song:
		resume_track = track
		resume_offset = music.get_playback_position()
	menu_song = true
	_play("Trailblazer_Music")

func play_song(id: String) -> void:
	if event_music: id = event_music
	if id.is_empty(): return
	if menu_song:
		menu_song = false
		if requested_song == id and not resume_track.is_empty():
			_play(resume_track,resume_offset)
			return
	elif requested_song == id and music.stream:
		return
	requested_song = id
	_play(id)

func restore_roam_music(world_song: String) -> void:
	event_music = ""
	cycling = false
	menu_song = false
	resume_track = ""
	resume_offset = 0.0
	requested_song = world_song
	_play(world_song)

func _play(id: String, offset := 0.0) -> void:
	var path := "res://audio/music/%s.mp3" % id
	if not ResourceLoader.exists(path): path="res://audio/music/%s.ogg"%id
	if ResourceLoader.exists(path):
		track = id
		music.stream = load(path)
		music.play(offset)
		music.stream_paused = not music_enabled or music_gain <= 0.0

## Pausing the player at zero retains its place in the track, including event music.
## Keep user volume/mute on the Music bus independent of cinematic automation.
func set_strike_music_gain(source: int, gain: float) -> void:
	if gain >= 1.0:
		if not strike_gains.erase(source): return
	else:
		strike_gains[source] = clampf(gain,0.0,1.0)
	var lowest := 1.0
	for level: float in strike_gains.values(): lowest = minf(lowest,level)
	if is_equal_approx(lowest,music_gain): return
	music_gain = lowest
	music.volume_db = MUSIC_LEVEL_DB + linear_to_db(maxf(0.0001,lowest))
	music.stream_paused = not music_enabled or lowest <= 0.0

func next_song() -> void:
	if event_music: return
	if not station.is_empty():
		_play(station[(station.find(track) + 1) % station.size()])

func _track_finished() -> void:
	if event_music:
		_play(event_music)
	elif cycling and not menu_song:
		next_song()
	elif not track.is_empty():
		_play(track)

func sfx(id: String, volume_db: float = -7.0) -> void:
	if not effects_enabled:
		return
	var path: String = sample_paths.get(id.to_lower(),"")
	if path.is_empty():
		return
	var voice := AudioStreamPlayer.new()
	voice.stream = load(path)
	voice.volume_db = volume_db
	add_child(voice)
	voice.finished.connect(voice.queue_free)
	voice.play()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("next_music_track") and not menu_song:
		cycling = true
		next_song()
		get_viewport().set_input_as_handled()


func _route_audio(node: Node) -> void:
	if node is AudioStreamPlayer3D: node.attenuation_filter_cutoff_hz = 20500
	if (node is AudioStreamPlayer or node is AudioStreamPlayer3D) and node.bus == &"Master":
		node.bus = &"Effects"
