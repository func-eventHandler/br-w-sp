extends Node
## Developer smoke test (not used by the game): plays the Sunshine Cup mission through the real
## main scene: marker, briefing, race, result card and the way back to free roam.
## godot --path . res://tools/br1/cup_check.tscn -- OUT_PREFIX

func _ready() -> void:
	var saved := {}
	for path in [Campaign.SAVE, Campaign.SAVE + ".bak"]:
		saved[path] = FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else null
	var prefix := str(OS.get_cmdline_user_args()[0])
	get_window().size = Vector2i(1280, 720)
	var main = load("res://frontend/main.tscn").instantiate()
	add_child(main)
	await _wait(1.0)
	while not preload("res://frontend/vehicle_preloader.gd").ready:
		await _wait(0.5)
	for child in main.get_children():
		if child.get_script() == preload("res://multiplayer/mode_picker.gd"):
			child.queue_free()
	Campaign.state.checkpoint = []
	Campaign.state.welcome = false
	Campaign.state.body = "Car"
	Campaign.state.world = "Jungle"
	Campaign.state.specials = []      # the Jungle is locked; the mission must still be there
	main.load_world()
	await _until(func(): return not main.switching)
	var roam = main.scene
	var pose: Transform3D = roam.world.markers["SpecialMissionSunshine_Marker"][0]
	roam.car.respawn_at(Transform3D(pose.basis, pose.origin - pose.basis.z * -22.0 + Vector3.UP * 0.5))
	await _wait(1.5)
	await _shot(prefix + "_marker.png")
	roam.car.respawn_at(Transform3D(pose.basis, pose.origin + Vector3.UP * 0.5))
	await _until(func(): return is_instance_valid(main.sheet) and not main.switching)
	await _wait(0.5)
	await _shot(prefix + "_briefing.png")
	var money := int(Campaign.state.money)
	main.sheet.race_requested.emit(main.sheet.mission_id)
	await _wait(0.5)
	await _until(func(): return not main.switching)
	var race = main.scene
	print("race ", race.track_id, " route ", race.world.route.size(), " cars ", race.cars.size())
	await _until(func(): return race.stage == "racing")
	await _wait(3.0)
	await _shot(prefix + "_race.png")
	race.conclude(true)
	await _until(func(): return race.stage == "results")
	await _wait(3.0)
	await _shot(prefix + "_result.png")
	print("paid ", int(Campaign.state.money) - money, " specials ", Campaign.state.specials, " record ", Campaign.state.records.get("SpecialMissionSunshine"))
	main.finish_race(race.result)
	await _wait(0.5)
	await _until(func(): return not main.switching)
	await _wait(1.0)
	print("back at ", main.scene.car.global_position, " marker ", pose.origin)
	await _shot(prefix + "_back.png")
	for path: String in saved:
		if saved[path] == null:
			DirAccess.remove_absolute(path)
		else:
			FileAccess.open(path, FileAccess.WRITE).store_buffer(saved[path])
	get_tree().quit()

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout

func _until(done: Callable) -> void:
	var limit := Time.get_ticks_msec() + 40000
	while not done.call() and Time.get_ticks_msec() < limit:
		await get_tree().process_frame
	if not done.call():
		print("TIMEOUT at ", get_stack()[1])

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
