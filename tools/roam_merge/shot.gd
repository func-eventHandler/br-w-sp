extends Node3D
## Developer screenshot helper (not used by the game).
## godot --path . res://tools/roam_merge/shot.tscn -- SPEC.json
## SPEC: {"layout":"WorldCityDay","casino":false,"size":[1280,720],"shots":[{"pos":[x,y,z],"look":[x,y,z],"fov":70,"ortho":metres(optional),"out":"C:/.../a.png"}]}

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var size: Array = spec.get("size", [1280, 720])
	get_window().size = Vector2i(int(size[0]), int(size[1]))
	var world = load("res://worlds/world.tscn").instantiate()
	world.play_ambience = false
	world.draw_distance = float(spec.get("draw_distance", 3000.0))
	add_child(world)
	world.build(str(spec.layout))
	if spec.get("no_fog", false):
		for env: WorldEnvironment in world.find_children("*", "WorldEnvironment", true, false):
			env.environment.fog_enabled = false
	if spec.get("casino", false):
		var casino = preload("res://roam/casino/casino.gd").new()
		add_child(casino)
		casino.setup(world, preload("res://roam/casino/casino.gd").placement(true, "")[0])
	var camera := Camera3D.new()
	camera.far = 20000
	add_child(camera)
	camera.make_current()
	for shot: Dictionary in spec.shots:
		camera.fov = float(shot.get("fov", 70))
		# "ortho": width in metres for a straight top-down map view
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL if shot.has("ortho") else Camera3D.PROJECTION_PERSPECTIVE
		camera.size = float(shot.get("ortho", 100))
		var pos := Vector3(shot.pos[0], shot.pos[1], shot.pos[2])
		var look := Vector3(shot.look[0], shot.look[1], shot.look[2])
		camera.global_position = pos
		camera.look_at(look, Vector3.UP if absf((look - pos).normalized().y) < 0.99 else Vector3.FORWARD)
		for i in 4:
			await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(str(shot.out))
		print("saved ", shot.out)
	get_tree().quit()
