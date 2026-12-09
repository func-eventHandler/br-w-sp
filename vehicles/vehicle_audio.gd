extends Node3D

const SpatialVoice := preload("res://race/spatial_voice.gd")

var effects_audible := true
var mixer: Node
var engine: AudioStreamPlayer3D
var skid: AudioStreamPlayer3D
var road: AudioStreamPlayer3D
var horn: AudioStreamPlayer3D
var bump: AudioStreamPlayer3D
var clunk: AudioStreamPlayer3D

func setup(model: String, family: String, player: bool) -> void:
	mixer = get_node_or_null("/root/GameAudio")
	effects_audible = true
	for child in get_children():
		child.free()
	var sound := "CarStationair"
	if model in ["F22", "Spitfire", "Apache", "Tank"]:
		sound = model + "Engine"
	elif family == "Boats":
		sound = "SpeedboatEngine"
	elif model == "AC130":
		sound = "SpitfireEngine"
	engine = add_sound(sound, true, -9.0 if player else -17.0)
	if player or get_parent().has_meta("remote_peer"):
		horn = add_sound("Horn", false, -4.0)
		if family in ["Cars", "Traffic"]:
			skid = add_sound("CarSkid", true, -80.0)
			road = add_sound("CarAsphalt", true, -80.0)

func add_sound(id: String, looping: bool, gain: float) -> AudioStreamPlayer3D:
	var speaker := AudioStreamPlayer3D.new()
	speaker.name = id
	var sample: AudioStream = load("res://vehicles/audio/%s_SFX.ogg" % id)
	if sample is AudioStreamWAV and looping:
		sample = sample.duplicate()
		sample.loop_mode = AudioStreamWAV.LOOP_FORWARD
		if sample.loop_end == 0:
			sample.loop_end = roundi(sample.get_length() * sample.mix_rate)
	speaker.stream = sample
	speaker.max_distance = 100.0
	speaker.volume_db = gain
	add_child(speaker)
	if looping:
		speaker.play()
	return speaker

func drive(speed_fraction: float, sliding: bool, sounding_horn: bool) -> void:
	if not is_instance_valid(engine):
		return
	var enabled: bool = not is_instance_valid(mixer) or bool(mixer.get("effects_enabled"))
	if enabled != effects_audible:
		effects_audible = enabled
		for speaker in get_children():
			speaker.stream_paused = not enabled
	if not enabled:
		return
	engine.pitch_scale = clampf(1.0 + 1.7 * speed_fraction, 1.0, 5.0)*float(get_parent().get_meta("event_pitch",1.0))
	if is_instance_valid(skid):
		skid.volume_db = -9.0 if sliding and speed_fraction > 0.15 else -80.0
		road.volume_db = linear_to_db(maxf(0.0001, speed_fraction * 0.24))
	if is_instance_valid(horn) and sounding_horn:
		horn.play()




## [M] Effect Manager plays both layers on a heavy collision, within 20 metres.
func impact(amount: float) -> void:
	if is_instance_valid(mixer) and not mixer.get("effects_enabled"):
		return
	if not is_instance_valid(bump):
		bump = _impact_voice("ImpactBump")
	bump.stream = preload("res://audio/sfx/Bump_SFX.ogg")
	bump.pitch_scale = randf_range(0.94, 1.08)
	bump.play()
	if amount >= 2.5:
		if not is_instance_valid(clunk):
			clunk = _impact_voice("ImpactClunk")
		clunk.stream = load("res://audio/sfx/Clunk%d.ogg" % randi_range(1,3))
		clunk.play()

func _impact_voice(label: String) -> AudioStreamPlayer3D:
	var speaker := AudioStreamPlayer3D.new()
	speaker.name = label
	speaker.max_distance = 20.0
	speaker.unit_size = 6.0
	speaker.volume_db = -5.0
	add_child(speaker)
	return speaker

func damage_transition(stage: int) -> void:
	if is_instance_valid(mixer) and not mixer.get("effects_enabled"):
		return
	var crash := _damage_voice("DamageCrash")
	crash.start(load("res://audio/sfx/Crash%d.ogg" % randi_range(1, 3)), global_position, -5.0, 20.0, 200.0)
	if stage == 2:
		var glass := _damage_voice("DamageGlass")
		glass.pitch_scale = randf_range(0.96, 1.04)
		glass.start(preload("res://audio/sfx/CrashGlass.ogg"), global_position, -5.0, 20.0, 100.0)

func _damage_voice(label: String) -> SpatialVoice:
	var voice := get_node_or_null(label) as SpatialVoice
	if not voice:
		voice = SpatialVoice.new()
		voice.name = label
		voice.top_level = true
		add_child(voice)
	return voice

func patrol_siren(active: bool) -> void:
	var siren := get_node_or_null("PatrolSiren") as SpatialVoice
	if not active or (is_instance_valid(mixer) and not mixer.get("effects_enabled")):
		if siren and siren.playing:
			siren.stop()
		return
	if not siren:
		siren = _damage_voice("PatrolSiren")
	if not siren.playing:
		siren.start(preload("res://audio/sfx/PoliceSiren_SFX.ogg"), global_position, -5.0, 20.0, 200.0, self)
