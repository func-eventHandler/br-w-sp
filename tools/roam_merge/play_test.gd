extends Node
## Developer smoke test (not used by the game): loads the free-roam scene, teleports the car
## and saves screenshots.  godot --path . res://tools/roam_merge/play_test.tscn -- SPEC.json
## SPEC: {"shots":[{"pos":[x,y,z],"yaw":deg,"wait":frames,"out":"..."}], "drive":seconds}

var saved := {}

func _ready() -> void:
	# Never leave test progress in the player's real save.
	for path in [Campaign.SAVE, Campaign.SAVE + ".bak"]:
		saved[path] = FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else null
	var spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0]))
	get_window().size = Vector2i(1280, 720)
	Campaign.state.checkpoint = []
	Campaign.state.welcome = false
	for key in Campaign.REGION_KEYS.values():
		Campaign.add_unique(Campaign.state.specials, key)
	for locked in spec.get("lock", []):
		Campaign.state.specials.erase(Campaign.REGION_KEYS[locked])
	Campaign.state.body = str(spec.get("body", "Car"))
	if spec.has("car"):
		Campaign.state.car = str(spec.car)
	if spec.has("world"):
		Campaign.state.world = str(spec.world)
		Campaign.state.spawn = ""
	if spec.has("seamless"):
		Campaign.BUILD.set("seamless_roam", bool(spec.seamless))
	if spec.has("money"):
		Campaign.state.money = int(spec.money)
	var started := Time.get_ticks_msec()
	var roam = load("res://roam/roam.tscn").instantiate()
	add_child(roam)
	print("roam ready in ", Time.get_ticks_msec() - started, " ms")
	roam.locations.entered.connect(func(type, id):
		print("  ENTERED ", type, " ", id, " with ", roam.car.vehicle_id if is_instance_valid(roam.car) else "?")
		if spec.get("close_games", false) and roam.casino:
			await get_tree().process_frame
			await get_tree().process_frame
			for game in roam.casino.games.values():
				if game.is_open():
					game.close())
	for i in 30:
		await get_tree().process_frame
	print("region at start: ", Campaign.state.world, " car ", roam.car.global_position)
	for shot: Dictionary in spec.shots:
		if shot.has("route"):
			await _drive_route(roam, shot)
			continue
		if shot.has("marker"):
			var mpose: Transform3D = roam.world.markers[str(shot.marker)][0]
			roam.car.respawn_at(Transform3D(mpose.basis, mpose.origin + Vector3.UP * 0.5))
		if shot.has("pos"):
			var pose := Transform3D(Basis(Vector3.UP, deg_to_rad(float(shot.get("yaw", 0)))), Vector3(shot.pos[0], shot.pos[1], shot.pos[2]))
			roam.car.respawn_at(pose)
		if shot.has("call"):
			var call_text := str(shot.call)
			if call_text.begins_with("enter:"):
				roam.entered("casino", call_text.get_slice(":", 1))
			elif call_text.begins_with("act:"):
				# act:<game marker id>:<method>, e.g. act:CasinoBlackjack:_deal
				roam.casino.games[call_text.get_slice(":", 1)].call(call_text.get_slice(":", 2))
			elif call_text.begins_with("auto:"):
				# auto:<game marker id>:<action>: answers every prompt of a turn-based game with <action>
				var auto_game = roam.casino.games[call_text.get_slice(":", 1)]
				var auto_action := call_text.get_slice(":", 2)
				var auto_timer := Timer.new()
				auto_timer.wait_time = 0.25
				auto_timer.timeout.connect(func(): auto_game._act(auto_action))
				add_child(auto_timer)
				auto_timer.start()
			match call_text:
				"roulette": roam.entered("casino", "CasinoRoulette")
				"spin": roam.casino.roulette._spin()
				"leave":
					for game in roam.casino.games.values():
						if game.is_open():
							game.close()
				"sign": roam.casino.sign_show.launch()
		var free_cam: Camera3D = null
		if shot.has("cam"):
			free_cam = Camera3D.new()
			add_child(free_cam)
			var at := Vector3(shot.cam[0], shot.cam[1], shot.cam[2])
			free_cam.look_at_from_position(at, Vector3(shot.look[0], shot.look[1], shot.look[2]), Vector3.UP)
			free_cam.far = 4000.0
			free_cam.make_current()
		if shot.has("throttle"):
			Input.action_press("accelerate", float(shot.throttle))
		for i in int(shot.get("wait", 90)):
			await get_tree().physics_frame
		Input.action_release("accelerate")
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(str(shot.out))
		print("fps ", Engine.get_frames_per_second(), " draw calls ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), " mem MB ", OS.get_static_memory_usage() / 1048576)
		if free_cam:
			free_cam.queue_free()
			if is_instance_valid(roam.car) and is_instance_valid(roam.car.chase_camera):
				roam.car.chase_camera.make_current()
		print("camera ", get_viewport().get_camera_3d().get_path() if get_viewport().get_camera_3d() else "none")
		print("money ", Campaign.state.money, " body ", Campaign.state.body)
		if roam.has_node("WorldRules") and roam.pursuit:
			var hidden: int = roam.locations.places.filter(func(p): return p.get("locked_hidden", false)).size()
			print("trespass '", roam.get_node("WorldRules").trespassing, "' stars ", roam.pursuit.level(roam.pursuit.local_heat()), " locked markers hidden ", hidden)
		print("saved ", shot.out, " region=", Campaign.state.world, " car=", roam.car.global_position, " speed=", roam.car.speed_mps)
	for path: String in saved:
		if saved[path] == null:
			DirAccess.remove_absolute(path)
		else:
			var file := FileAccess.open(path, FileAccess.WRITE)
			file.store_buffer(saved[path])
	get_tree().quit()


static func _pose(at: Vector3, toward: Vector3) -> Transform3D:
	var d := toward - at
	return Transform3D(Basis(Vector3.UP, atan2(-d.x, -d.z)), at + Vector3.UP)


func _steer(value: float) -> void:
	Input.action_release("steer_left")
	Input.action_release("steer_right")
	if value < -0.02:
		Input.action_press("steer_left", minf(1.0, -value))
	elif value > 0.02:
		Input.action_press("steer_right", minf(1.0, value))


## Autopilot: follows {"route":[[x,y,z],...]} (8 m spacing) with the player's own inputs, logs
## stalls, falls and drift off the road, and saves a chase-camera shot every "every" waypoints.
func _drive_route(roam, shot: Dictionary) -> void:
	var pts: Array[Vector3] = []
	for p in shot.route:
		pts.append(Vector3(p[0], p[1], p[2]))
	var car = roam.car
	var cruise := float(shot.get("speed", 32.0))
	var every := int(shot.get("every", 25))
	var prefix := str(shot.get("out", "route"))
	var name := str(shot.get("name", prefix))
	car.respawn_at(_pose(pts[0], pts[1]))
	var idx := 0
	var best_idx := 0
	var best_time := 0.0
	var clock := 0.0
	var next_shot := 0
	var region := str(Campaign.state.world)
	var stalls := 0
	var falls := 0
	var off_max := 0.0
	var off_at := Vector3.ZERO
	var limit := float(shot.get("timeout", pts.size() * 1.2))
	print("ROUTE ", name, " start ", pts[0], " waypoints ", pts.size(), " vehicle ", car.vehicle_id)
	while idx < pts.size() - 2 and clock < limit:
		await get_tree().physics_frame
		var dt := get_physics_process_delta_time()
		clock += dt
		var here: Vector3 = car.global_position
		# progress = nearest waypoint a little ahead of the current one
		var nearest := idx
		var nd := INF
		for j in range(idx, mini(idx + 12, pts.size())):
			var dd := here.distance_to(pts[j])
			if dd < nd:
				nd = dd
				nearest = j
		idx = nearest
		var flat := Vector2(here.x - pts[idx].x, here.z - pts[idx].z).length()
		if flat > off_max:
			off_max = flat
			off_at = here
		if str(Campaign.state.world) != region:
			print("  region ", region, " -> ", Campaign.state.world, " at ", here.snapped(Vector3.ONE * 0.1), " t=", snappedf(clock, 0.1))
			region = str(Campaign.state.world)
		if idx > best_idx:
			best_idx = idx
			best_time = clock
		var reset := -1
		if here.y < pts[idx].y - 8.0:
			falls += 1
			print("  FALL at ", here.snapped(Vector3.ONE * 0.1), " road y ", snappedf(pts[idx].y, 0.1), " wp ", idx)
			reset = idx + 2
		elif clock - best_time > 4.0:
			stalls += 1
			print("  STALL at ", here.snapped(Vector3.ONE * 0.1), " wp ", idx, " speed ", snappedf(car.speed_mps, 0.1))
			reset = idx + 3
		if reset >= 0:
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("%s_%03d_%s.png" % [prefix, idx, "fall" if falls and here.y < pts[idx].y - 8.0 else "stall"])
			reset = mini(reset, pts.size() - 2)
			car.respawn_at(_pose(pts[reset], pts[reset + 1]))
			idx = reset
			best_idx = reset
			best_time = clock
			continue
		var look := clampi(2 + int(car.speed_mps / 12.0), 2, 6)
		var target := pts[mini(idx + look, pts.size() - 1)]
		var local: Vector3 = car.to_local(target)
		var angle := atan2(local.x, -local.z)
		# slow for bends coming up within ~60 m
		var a0 := pts[mini(idx + 1, pts.size() - 1)] - pts[idx]
		var bend := 0.0
		for k in range(idx + 2, mini(idx + 8, pts.size())):
			var a1 := pts[k] - pts[k - 1]
			bend = maxf(bend, absf(Vector2(a0.x, a0.z).angle_to(Vector2(a1.x, a1.z))))
		var want := cruise / (1.0 + bend * 2.2 + absf(angle) * 1.5)
		_steer(clampf(angle / 0.45, -1.0, 1.0))
		if car.speed_mps < want:
			Input.action_press("accelerate")
			Input.action_release("brake")
		else:
			Input.action_release("accelerate")
			if car.speed_mps > want + 4.0:
				Input.action_press("brake")
			else:
				Input.action_release("brake")
		if idx >= next_shot:
			next_shot = idx + every
			await RenderingServer.frame_post_draw
			var file := "%s_%03d.png" % [prefix, idx]
			get_viewport().get_texture().get_image().save_png(file)
			print("  shot ", file.get_file(), " wp ", idx, " at ", here.snapped(Vector3.ONE * 0.1), " ", region, " speed ", snappedf(car.speed_mps, 0.1))
	for action in ["accelerate", "brake", "steer_left", "steer_right"]:
		Input.action_release(action)
	print("ROUTE ", name, " done=", idx >= pts.size() - 2, " wp ", idx, "/", pts.size(), " time ", snappedf(clock, 0.1), " s stalls ", stalls, " falls ", falls, " max off-road ", snappedf(off_max, 0.1), " m at ", off_at.snapped(Vector3.ONE * 0.1))
