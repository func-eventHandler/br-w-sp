extends Node3D

signal selected(action: String)
signal flight_finished

const ART := "res://frontend/art/"
const MAIN := {
	"NewGameButton": "New game", "ContinueButton": "Continue", "OptionsButton": "Options",
	"HelpButton": "Help", "StatsButton": "Stats", "AchievementsButton": "Achievements", "QuitButton": "Quit"
}
const TITLE := ["TitleLogo", "TitleStartButton", "TitleStartGlowButton", "TitleLogoShadow", "LogoGotyPlate", "TitleLogoAfterburner1"]
const INTRO_SOUNDS := {1:"FlamethrowerLogo_SFX",50:"ExplosionMedium_SFX",55:"ExplosionLarge_SFX",
	74:"Rollover_SFX",75:"Bump_SFX",84:"Rollover_SFX",94:"Rollover_SFX"}

var pages := preload("res://frontend/menu_pages.gd").new()
var camera := Camera3D.new()
var stage: Node3D
var page := "title"
var hits: Array[Dictionary] = []
var controls := Control.new()
var hovered := ""
var animation: AnimationPlayer
var models := {}
var sound_frame := 0
var clouds: MeshInstance3D
var cloud_origin: Vector3
var time := 0.0
var target_pose: Transform3D
var moving := false
var return_camera: Camera3D
var ground_pose := Transform3D.IDENTITY
var descending := false
var intro_blasts
var wind := AudioStreamPlayer.new()
var page_controls := Control.new()
var extra_button := Button.new()
var extra_options
var paused_menu := false
var cheat_hint := Label.new()

func _ready() -> void:
	stage = load(ART + "Menu.fbx").instantiate()
	add_child(stage)
	var quit_assembly: Node3D = load(ART + "QuitButton.fbx").instantiate()
	stage.add_child(quit_assembly)
	quit_assembly.position = Vector3(6.4, 622.5, -4.25)
	for child in stage.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		models[str(mesh.name)] = mesh
		for i in mesh.mesh.get_surface_count():
			var source := mesh.mesh.surface_get_material(i)
			if source:
				mesh.set_surface_override_material(i, _material(source.resource_name.trim_suffix("_Material")))
	for light in stage.find_children("*", "Light3D", true, false):
		light.hide()
	clouds = models.Clouds
	cloud_origin = clouds.position
	animation = stage.find_children("*", "AnimationPlayer", true, false)[0]
	add_child(camera)
	camera.fov = 32.0
	camera.far = 1800
	camera.current = true
	# Director overlays its Menu camera on a World camera climbing above the
	# saved vehicle. Align the authored sky stage over that exact location.
	if is_instance_valid(return_camera):
		ground_pose = return_camera.global_transform
	else:
		var background = preload("res://worlds/world.tscn").instantiate()
		background.top_level = true
		background.play_ambience = false
		background.movable_props = false
		background.build_collisions = false
		add_child(background)
		var stream_frames := OS.has_feature("web") and Online.enabled
		set_process(false)
		await background.build("World"+str(Campaign.state.world)+Campaign.BUILD.time_of_day, {}, {}, get_tree() if stream_frames else null)
		if stream_frames: Online.load_mark("Menu flyover")
		set_process(true)
		var spawn: Transform3D = background.markers.get(Campaign.state.spawn,[background.spawn_transform()])[0]
		var saved: Array = Campaign.state.checkpoint
		if saved.size() == 4:
			spawn = Transform3D(Basis(Vector3.UP,float(saved[3])),Vector3(saved[0],saved[1],saved[2]))
		ground_pose = spawn.translated_local(Vector3(0,2,5.5))
		ground_pose.basis = ground_pose.basis.rotated(ground_pose.basis.x,deg_to_rad(-8))
	var direction := -ground_pose.basis.z
	global_transform = Transform3D(Basis(Vector3.UP,atan2(-direction.x,-direction.z)),ground_pose.origin)
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	camera.far = 10000
	var scene_env := get_world_3d().environment
	if scene_env:
		camera.environment = scene_env.duplicate()
		camera.environment.fog_depth_begin = 0.0
		camera.environment.fog_depth_end = 1800.0
	var sun := DirectionalLight3D.new()
	sun.light_energy = 0.45
	sun.light_cull_mask = 1 << 9
	sun.rotation_degrees = Vector3(-58, -22, 0)
	sun.light_energy = 0.65
	add_child(sun)
	add_child(controls)
	controls.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wind.stream = preload("res://audio/sfx/AmbientWind_SFX.ogg")
	wind.volume_db = -8
	add_child(wind)
	wind.finished.connect(wind.play)
	wind.play()
	intro_blasts = preload("res://race/blast.gd").new()
	intro_blasts.top_level = true
	add_child(intro_blasts)
	intro_blasts.global_transform = Transform3D.IDENTITY
	intro_blasts.scale = Vector3(2.0,2.0,2.0)
	extra_button.text="BR:W options"
	extra_button.position=Vector2(12,400)
	extra_button.pressed.connect(func():show_page("BRW"))
	add_child(page_controls)
	page_controls.mouse_filter=Control.MOUSE_FILTER_IGNORE
	page_controls.add_child(extra_button)
	extra_options=preload("res://frontend/world_options.gd").new()
	add_child(extra_options)
	extra_options.build(self)
	cheat_hint.text = "T   TRACK EDITOR"
	cheat_hint.add_theme_font_override("font",preload("res://frontend/fonts/Bebas.ttf"))
	cheat_hint.add_theme_constant_override("outline_size",3)
	cheat_hint.position = Vector2(352,425)
	page_controls.add_child(cheat_hint)
	if paused_menu:
		camera.global_transform = ground_pose
		show_page("main")
		GameAudio.play_menu_music()
	else:
		show_page("title")
		animation.play("Take 001")
		Online.load_mark("")

func _material(key: String) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.roughness = 1
	var alias: String = {"MenuOptionsButton":"MenuOptions","MenuOptionsCopy":"MenuOptions","OptionsHeader":"MenuOptions",
		"WarningMenuOptions":"MenuOptions","CloudsScrolling2":"CloudsScrolling","Slider":"Scroller","SliderBar":"Scroller","Stats":"Statistics"}.get(key,key)
	var path := ART + "%s_Texture.png" % alias
	if ResourceLoader.exists(path):
		mat.albedo_texture = load(path)
	if key in ["MenuOptionsButton","MenuOptionsCopy","OptionsHeader","Slider","SliderBar","Stats","Help","Trophies","BlackLayer3D2","WarningMenuOptions","WarningBlackOverlay"]:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.render_priority = -2 if key == "BlackLayer3D2" else 1
		if key == "BlackLayer3D2": mat.albedo_color = Color(0,0,0,0.18)
		if key == "WarningBlackOverlay": mat.albedo_color = Color(0,0,0,0.55)
		if key == "WarningMenuOptions": mat.render_priority = 12
	if "Cloud" in key or "Glow" in key or key in ["LogoShadow", "LogoAdd"]:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if "Cloud" in key:
		mat.albedo_color.a = randf_range(0.45, 0.70)
	if key == "LogoAdd":
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	return mat

func show_page(next: String) -> void:
	if not stage:
		page = next
		return
	var change := next != page
	page = next
	extra_button.visible=page=="Options"
	extra_options.visible=page=="BRW"
	extra_options.surface.render_target_update_mode=SubViewport.UPDATE_ALWAYS if page=="BRW" else SubViewport.UPDATE_DISABLED
	cheat_hint.visible = page == "main" and (Campaign.state.get("cheat_save",false) or not Online.party.is_empty())
	hovered = ""
	for child in controls.get_children():
		child.hide()
		child.queue_free()
	hits.clear()
	pages.prepare(self)
	var title := page == "title"
	for id in models:
		var mesh: MeshInstance3D = models[id]
		var show_mesh: bool = id in TITLE if title else (MAIN.has(id) or MAIN.has(str(id).replace("GlowButton", "Button")))
		if page == "confirm": show_mesh = show_mesh or str(id).begins_with("MainWarning")
		if page in pages.PAGES:
			show_mesh = pages.meshes_visible(str(id),page) or id in [page+"Button",page+"GlowButton"]
		if not title and str(id).begins_with("Continue") and not Campaign.has_save:
			show_mesh = false
		# Clouds above the button plane belong to the fly-through between camera positions.
		var cloud: bool = str(id).begins_with("Cloud") or id == "LowerCloudsScrolling"
		if cloud:
			show_mesh = title or stage.to_local(mesh.global_position).y < 620.0
		mesh.layers = (1 << 9) if show_mesh else 0
	var station := page if page in pages.PAGES else ("Title" if title else "Main")
	target_pose = (stage.find_child(station+"_Dummy", true, false) as Node3D).global_transform.orthonormalized()
	if page=="BRW":
		var station_pose: Transform3D=stage.find_child("Options_Dummy",true,false).global_transform.orthonormalized()
		target_pose=station_pose.rotated_local(Vector3.RIGHT,deg_to_rad(64))
		extra_options.global_transform=target_pose.translated_local(Vector3(0,0,-8.0))
	moving = change and is_visible_in_tree()
	if not moving:
		camera.global_transform = target_pose
	var choices := {"TitleStartButton":"Start"} if title else MAIN
	if page == "confirm": choices = {"MainWarningYesButton":"Confirm new game","MainWarningNoButton":"Back"}
	if page in pages.PAGES:
		choices = pages.choices(page)
	if page=="BRW": choices={}
	for id in choices:
		if models[id].layers != 0:
			_add_hit(models[id], choices[id])
	_update_hits()
	if not hits.is_empty():
		hits[0].control.grab_focus()

func _add_hit(mesh: MeshInstance3D, action: String) -> void:
	var b := Button.new()
	b.name = action.replace(" ", "")
	b.flat = true
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.focus_mode = Control.FOCUS_ALL
	b.tooltip_text = action
	for style in ["normal","hover","pressed","focus"]:
		b.add_theme_stylebox_override(style, StyleBoxEmpty.new())
	controls.add_child(b)
	hits.append({"id":action, "mesh":mesh, "control":b})
	b.mouse_entered.connect(_highlight.bind(action))
	b.focus_entered.connect(_highlight.bind(action))
	b.pressed.connect(_choose.bind(action))

func _update_hits() -> void:
	for item in hits:
		var mesh: MeshInstance3D = item.mesh
		var button: Button = item.control
		var local := mesh.get_aabb()
		var first := true
		var projected := Rect2()
		for i in 8:
			var p := mesh.global_transform * local.get_endpoint(i)
			if camera.is_position_behind(p):
				continue
			var point := controls.get_global_transform_with_canvas().affine_inverse() * camera.unproject_position(p)
			if first:
				projected = Rect2(point, Vector2.ZERO)
				first = false
			else:
				projected = projected.expand(point)
		button.visible = not first
		if not first:
			projected = projected.grow(4.0)
			button.position = projected.position
			button.size = projected.size

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	time += delta
	clouds.position = cloud_origin + Vector3(sin(time * 0.048), 0, -cos(time * 0.048)) * 6.5
	if moving:
		var weight := 1.0 - pow(0.78, delta * 32.0)
		camera.global_transform = camera.global_transform.interpolate_with(target_pose, weight)
		if camera.global_position.distance_to(target_pose.origin)<0.025 and camera.global_basis.z.dot(target_pose.basis.z)>0.9999:
			camera.global_transform = target_pose
			moving = false
	if descending:
		var height := camera.global_position.distance_to(ground_pose.origin)
		var weight := 1.0-pow(0.78,delta*32)
		camera.global_position = camera.global_position.lerp(ground_pose.origin,weight)
		if height < 14:
			camera.global_basis = camera.global_basis.slerp(ground_pose.basis,weight)
		models.LowerCloudsScrolling.layers = (1 << 9) if height > 90 else 0
		if height < 0.04:
			descending = false
			flight_finished.emit()
			return
	if page == "title" and animation.is_playing():
		var frame := floori(animation.current_animation_position * 30)
		for cue in INTRO_SOUNDS:
			if cue > sound_frame and cue <= frame:
				GameAudio.sfx(INTRO_SOUNDS[cue], -11)
		for cue in [50,55,80]:
			if cue > sound_frame and cue <= frame:
				if cue == 80:
					GameAudio.play_menu_music()
				else:
					var dummy: Node3D = stage.find_child("LogoExplosion%d_Dummy" % (1 if cue==50 else 2),true,false)
					intro_blasts.burst(dummy.global_position,2.56,0.22)
		sound_frame = frame
	_update_hits()

func descend() -> void:
	if descending: return
	controls.hide()
	extra_button.hide()
	extra_options.hide()
	cheat_hint.hide()
	moving = false
	descending = true
	GameAudio.sfx("PauseResume_SFX",-7)
	await flight_finished

func _highlight(action: String) -> void:
	if action != hovered:
		GameAudio.sfx("Rollover_SFX", -15)
	hovered = action
	for item in hits:
		var mesh: MeshInstance3D = item.mesh
		for i in mesh.mesh.get_surface_count():
			var mat := mesh.get_surface_override_material(i) as StandardMaterial3D
			if mat:
				if item.id == "Scroll": continue
				var rest := Color(0.55,0.55,0.55,0.6) if pages.OPTIONS.has(item.id) else Color.WHITE
				mat.albedo_color = Color(1, 0.84, 0.34) if item.id == hovered else rest
				mat.emission_enabled = true if item.id == hovered else false
				#mat.emission_intensity = 10.0
				mat.emission_energy_multiplier = 100.0

func _choose(action: String) -> void:
	if action == "Scroll": return
	GameAudio.sfx("Back_SFX" if action == "Back" else "Select_SFX")
	if action in pages.PAGES:
		show_page(action)
	elif pages.OPTIONS.has(action):
		pages.choose_option(action)
	elif action == "Back":
		show_page("main")
	elif action == "Start":
		show_page("main")
		if not GameAudio.menu_song: GameAudio.play_menu_music()
	else:
		selected.emit(action)

func _input(event: InputEvent) -> void:
	if is_visible_in_tree() and page=="BRW" and extra_options.forward_input(event,camera):
		get_viewport().set_input_as_handled()
	elif is_visible_in_tree() and page in pages.PAGES and pages.scroll_input(event):
		get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if is_visible_in_tree() and page != "title" and event.is_action_pressed("ui_cancel"):
		if page=="BRW": show_page("Options")
		elif page == "main" and paused_menu:
			selected.emit("Continue")
		else:
			show_page("title" if page == "main" else "main")
		get_viewport().set_input_as_handled()





func suspend(paused: bool) -> void:
	page_controls.visible=not paused
	controls.visible = not paused
	visible = not paused
	if not paused and not hits.is_empty():
		hits[0].control.grab_focus()
