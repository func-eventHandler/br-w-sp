extends Node
## Developer smoke test (not used by the game): runs the casino's Sunshine Cup race scene, lets the
## AI drive and saves screenshots.  godot --path . res://tools/br1/race_check.tscn -- OUT_PREFIX [seconds]

var saved := {}

func _ready() -> void:
	for path in [Campaign.SAVE, Campaign.SAVE + ".bak"]:
		saved[path] = FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else null
	var args := OS.get_cmdline_user_args()
	var prefix := str(args[0])
	var seconds := float(args[1]) if args.size() > 1 else 30.0
	get_window().size = Vector2i(1280, 720)
	var race = load("res://race/race.tscn").instantiate()
	race.configure("SpecialMissionSunshine", Campaign.state.car, Campaign.loadout(Campaign.state.car))
	race.result_ready.connect(func(r): print("result ", r))
	add_child(race)
	if not race.loaded: await race.playable
	print("route points ", race.world.route.size(), " cars ", race.cars.size(), " stage ", race.stage)
	await _shot(prefix + "_grid.png")
	var t := 0.0
	var step := 5.0
	while t < seconds:
		Input.action_press("accelerate", 1.0)
		for i in int(step * 60):
			await get_tree().physics_frame
		t += step
		var line := "t=%.0f stage=%s " % [t, race.stage]
		for c in race.cars:
			line += "[%s %.0f,%.0f,%.0f %.0f m/s] " % [c.name, c.global_position.x, c.global_position.y, c.global_position.z, c.speed_mps]
		print(line)
		if int(t) % 15 == 0:
			await _shot("%s_%03d.png" % [prefix, int(t)])
	Input.action_release("accelerate")
	var money := int(Campaign.state.money)
	var specials: int = Campaign.state.specials.size()
	Campaign.complete({"track_id": "SpecialMissionSunshine", "won": true, "cash": 0, "time_ms": 200000})
	print("story missions unchanged ", Campaign.state.specials.size() == specials)
	print("pay check ", int(Campaign.state.money) - money)
	for path: String in saved:
		if saved[path] == null:
			DirAccess.remove_absolute(path)
		else:
			var file := FileAccess.open(path, FileAccess.WRITE)
			file.store_buffer(saved[path])
	get_tree().quit()

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)
