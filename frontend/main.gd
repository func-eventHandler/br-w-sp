extends Node

const PanelSheet := preload("res://frontend/panel.gd")
var scene
var sheet
var overlays := CanvasLayer.new()
var shop_changed := false
var result_recorded := false
var switching := false
var pause_menu
var track_editor
var interrupted_document
var pending_cheats := false
var menu_flying := false
var landing := false
var quitting := false

func _ready() -> void:
	get_tree().auto_accept_quit = false
	overlays.layer = 12
	add_child(overlays)
	if not preload("res://frontend/vehicle_preloader.gd").ready:
		var loading:=Label.new()
		loading.text="Loading vehicles and weapons…"
		loading.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
		loading.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
		overlays.add_child(loading)
		loading.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		await preload("res://frontend/vehicle_preloader.gd").warm(self,loading)
		loading.queue_free()
	show_mode_picker(Online.last_disconnect)
	Online.last_disconnect = ""
	Online.launch_requested.connect(_party_launch)
	Online.disconnected.connect(_network_closed)
	if not get_parent().has_node("FPSCounter"):
		var counter := preload("res://fps.tscn").instantiate()
		counter.name = "FPSCounter"
		add_sibling.call_deferred(counter)

func show_mode_picker(reason := "") -> void:
	var picker = preload("res://multiplayer/mode_picker.gd").new()
	add_child(picker)
	picker.chosen.connect(show_title,CONNECT_ONE_SHOT)
	if not reason.is_empty(): picker._failed(reason)

func _network_closed(_reason: String) -> void:
	if quitting: return
	if is_instance_valid(scene) and scene.has_method("remember"): scene.remember()
	Campaign.playing = false
	set_process_input(false)
	# Replace the scene as a unit so an outstanding fade cannot reopen a room.
	get_tree().reload_current_scene.call_deferred()

func _party_launch(id: String, document: Dictionary) -> void:
	if is_instance_valid(track_editor):
		interrupted_document = track_editor.doc
		track_editor.queue_free()
		track_editor = null
	if id == "custom": launch_custom_track(document)
	else: start_race(id)

func clear_scene() -> void:
	remove_sheet()
	for extra in [pause_menu]:
		if is_instance_valid(extra):
			remove_child(extra)
			extra.queue_free()
	pause_menu = null
	if is_instance_valid(scene):
		remove_child(scene)
		scene.queue_free()
	scene = null

func show_title() -> void:
	clear_scene()
	if Online.enabled: Online.enter_location("","Main menu")
	Campaign.playing = false
	scene = preload("res://frontend/title_stage.gd").new()
	add_child(scene)
	scene.selected.connect(menu_selected)


func menu_selected(action: String) -> void:
	if menu_flying or quitting: return
	match action.to_lower():
		"mode picker":
			if scene and scene.has_method("remember"): scene.remember()
			Campaign.playing=false
			if Online.enabled: Online.stop()
			Online.last_disconnect=""
			get_tree().reload_current_scene.call_deferred()
		"new game":
			pending_cheats = Input.is_key_pressed(KEY_INSERT)
			print(pending_cheats)
			if Campaign.has_save:
				var menu = pause_menu if is_instance_valid(pause_menu) else scene
				menu.show_page("confirm")
			else:
				start_from_menu()
		"confirm new game":
			start_from_menu()
		"continue":
			continue_from_menu()
		"quit":
			quit_game()
		"stats","achievements","help","options":
			details(action)

func new_game() -> void:
	Campaign.start_new(pending_cheats or Input.is_key_pressed(KEY_INSERT))
	print("started with pending_cheats = ", pending_cheats)
	pending_cheats = false
	load_world()

func load_world(pursuit_heat := 0) -> void:
	if switching:
		return
	switching = true
	var transition: bool = is_instance_valid(scene) and (scene.has_method("remember") or scene.has_method("configure") and scene.has_signal("finished"))
	if transition:
		await preload("res://frontend/scene_fade.gd").fade(overlays,1.0,0.5)
	Online.load_mark("World transition")
	clear_scene()
	var shade := TextureRect.new()
	shade.texture = load("res://frontend/art/PreLoaderImage_Texture.png")
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	overlays.add_child(shade)
	shade.visible = not landing
	await get_tree().process_frame
	await get_tree().process_frame
	Online.load_mark("Roam scene resources")
	scene = load("res://roam/roam.tscn").instantiate()
	scene.arrival_heat = pursuit_heat
	scene.shop_requested.connect(open_shop)
	scene.briefing_requested.connect(briefing)
	scene.casino_race_requested.connect(start_casino_race)
	scene.pause_requested.connect(pause_game)
	scene.travel_requested.connect(load_world.call_deferred)
	Online.prepare_game(scene)
	add_child(scene)
	if not scene.loaded: await scene.playable
	Online.load_mark("World first render")
	shade.queue_free()
	if transition or landing:
		await preload("res://frontend/scene_fade.gd").fade(overlays,0.0,0.25)
	Online.load_mark("")
	landing = false
	Campaign.playing = true
	switching = false

func start_from_menu() -> void:
	pending_cheats = pending_cheats or Input.is_physical_key_pressed(KEY_INSERT)
	if is_instance_valid(sheet): close_sheet()
	var menu = pause_menu if is_instance_valid(pause_menu) else scene
	menu_flying = true
	await menu.descend()
	await preload("res://frontend/scene_fade.gd").fade(overlays,1.0,0.15)
	landing = true
	menu_flying = false
	new_game()

func continue_from_menu() -> void:
	var menu = pause_menu if is_instance_valid(pause_menu) else scene
	menu_flying = true
	await menu.descend()
	menu_flying = false
	if menu == pause_menu:
		menu.hide()
		remove_child(menu)
		menu.queue_free()
		pause_menu = null
		scene.car.chase_camera.make_current()
		scene.suspend(false)
		GameAudio.play_song(str(Campaign.events["World"+str(Campaign.state.world)+Campaign.BUILD.time_of_day].Music))
	else:
		await preload("res://frontend/scene_fade.gd").fade(overlays,1.0,0.15)
		landing = true
		load_world()

func create_sheet(title: String) -> void:
	remove_sheet()
	if is_instance_valid(pause_menu):
		pause_menu.suspend(true)
	elif scene and scene.has_method("suspend"):
		scene.suspend(true)
	elif scene:
		scene.hide()
	sheet = PanelSheet.new()
	overlays.add_child(sheet)
	sheet.clear(title)
	sheet.closed.connect(close_sheet)

func remove_sheet() -> void:
	if is_instance_valid(sheet):
		overlays.remove_child(sheet)
		sheet.queue_free()
	sheet = null

func close_sheet() -> void:
	remove_sheet()
	if is_instance_valid(pause_menu):
		pause_menu.suspend(false)
	elif scene and scene.has_method("suspend"):
		scene.suspend(false)
	elif scene:
		scene.show()
		scene.show_page("main")

func pause_game() -> void:
	if is_instance_valid(pause_menu) or DebugTools.dock or switching:
		return
	scene.remember()
	scene.suspend(true)
	pause_menu = preload("res://frontend/title_stage.gd").new()
	pause_menu.return_camera = scene.car.chase_camera
	pause_menu.paused_menu = true
	add_child(pause_menu)
	pause_menu.selected.connect(menu_selected)
	GameAudio.sfx("PauseResume_SFX",-7)

func return_to_title() -> void:
	scene.remember()
	show_title.call_deferred()

func details(action: String) -> void:
	create_sheet(action)
	var state := Campaign.state
	match action.to_lower():
		"stats":
			var counts := [0,0,0]
			for id: String in state.activities:
				if id.begins_with("TimeTrial"): counts[0] += 1
				if id.begins_with("Rampage"): counts[1] += 1
				if id.begins_with("Demolition"): counts[2] += 1
			var nukes := 0
			for id: String in state.collected:
				if id.begins_with("NuclearDetonator"): nukes += 1
			var values := ["$%d" % state.money,"%d min" % (float(state.seconds)/60),"%d / 36" % state.wins.size(),"%d / 13" % state.specials.size(),state.wrecks,state.kills,"%d / 15" % state.cars.size(),"%d / 36" % state.packages.size(),"%d / 8" % counts[0],"%d / 7" % counts[1],"%d / 7" % counts[2],"%d / 15" % nukes,"%d / 5" % state.landmarks.size()]
			for i in values.size():
				sheet.note("%s     %s" % [Campaign.text_for("Stats%d" % (i+1)),values[i]])
		"achievements":
			var earned := [state.wins.size() >= 36,state.specials.size() >= 13,state.cars.size() >= 15,state.packages.size() >= 36,state.money >= 1000000000]
			for i in 5:
				sheet.note("%s   •   %s" % [Campaign.text_for("TrophyHeader%d" % (i+1)), "Awarded" if earned[i] else Campaign.text_for("TrophySub%d" % (i+1)).capitalize()])
		"options":
			for key in ["sound","music","bloom"]:
				sheet.action("%s     %s" % [key.capitalize(),"On" if state.settings.get(key,false) else "Off"], toggle.bind(key))
			if not "Tank" in state.cars and Campaign.has_save:
				sheet.action("Import Burnin' Rubber 3 reward",import_br3)
			sheet.action("Antialiasing     %s" % ["Off","2×","4×","8×"][int(state.settings.msaa)],toggle.bind("msaa"))
		"help":
			sheet.note("Drive to the glowing pickups. Find tickets and bring them to the yellow Ticket Office marker to enter a challenge. Return to the blue Safe House to change cars.")
			for line in ["↑ / ↓     Accelerate, brake and reverse","← / →     Steer     •     Shift     Drift","Z / X     Primary and secondary weapons","C     Rear view     •     L     Lights     •     H     Horn","Tab     Area map     •     R     Recover vehicle","Esc / P     Pause     •     M     Mute","A / D     Strafe in aircraft","Ctrl + Shift + C     Free camera and photo controls"]:
				sheet.note(line)
	sheet.back()

func toggle(key: String) -> void:
	if key == "msaa":
		Campaign.state.settings.msaa = (int(Campaign.state.settings.msaa) + 1) % 4
	else:
		Campaign.state.settings[key] = not Campaign.state.settings.get(key,false)
	Campaign.apply_settings()
	if Campaign.has_save:
		Campaign.save()
	details("Options")

func open_shop(kind: String, id: String, event_id := "") -> void:
	if switching or is_instance_valid(sheet):
		return
	switching = true
	scene.hold_for_shop(true)
	var fade := preload("res://frontend/scene_fade.gd")
	await fade.fade(overlays,1.0,0.25 if kind == "SafeHouse" else 0.0)
	GameAudio.sfx("Marker_SFX")
	sheet = preload("res://frontend/shop.gd").new()
	overlays.add_child(sheet)
	sheet.open(kind,id,scene,event_id)
	sheet.process_mode = Node.PROCESS_MODE_DISABLED
	sheet.closed.connect(close_shop)
	sheet.race_requested.connect(start_race)
	sheet.custom_race_requested.connect(launch_custom_track)
	sheet.equipment_changed.connect(func(): shop_changed = true)
	await fade.fade(overlays,0.0,0.5 if kind == "SafeHouse" else 0.25)
	sheet.process_mode = Node.PROCESS_MODE_INHERIT
	switching = false

func close_shop() -> void:
	if switching:
		return
	switching = true
	var safe_house: bool = sheet.kind == "SafeHouse"
	var fade := preload("res://frontend/scene_fade.gd")
	await fade.fade(overlays,1.0,0.5 if safe_house else 0.0)
	remove_sheet()
	scene.hold_for_shop(false,shop_changed)
	shop_changed = false
	await fade.fade(overlays,0.0,0.25)
	switching = false


func briefing(id: String) -> void:
	open_shop("DailyChallenge" if id.begins_with("DailyChallenge") else "SpecialMission",scene.vehicle_id(),id)

func start_race(id: String, from_toolkit := false) -> void:
	var toolkit := from_toolkit and bool(Campaign.state.get("cheat_save",false))
	var invited: bool = Online.enabled and Online.races.launching
	var challenge := (toolkit or invited) and id in preload("res://race/toolkit_missions.gd").IDS
	if switching or (not challenge and (not Campaign.events.has(id) or (not toolkit and not invited and not Campaign.allowed(id)))):
		return
	if Online.request_race(id): return
	switching = true
	if scene.has_method("remember"):
		scene.remember()
	var fade := preload("res://frontend/scene_fade.gd")
	await fade.fade(overlays,1.0,0.5)
	clear_scene()
	# Let queued roam physics bodies, audio voices and renderer instances retire
	# before allocating the race on the single-threaded Web runtime.
	if Online.enabled and OS.has_feature("web"):
		await get_tree().physics_frame
		await get_tree().process_frame
		await get_tree().process_frame
	scene = load("res://race/race.tscn").instantiate()
	if challenge:
		var document := preload("res://race/toolkit_missions.gd").course(id)
		scene.toolkit_id = id
		if id=="BRWCoreDefense":
			var starter:=preload("res://race/defense/operations.gd").fresh_driver()
			scene.configure_custom(document,starter.car,preload("res://race/defense/operations.gd").loadout(starter))
		else:
			scene.configure_custom(document,"EscapePlanVan" if id=="BRWEscapePlan" else Campaign.state.car,{"primary":"None","secondary":"None"})
		scene.finished.connect(func(result):
			if result.get("retry",false): start_race.call_deferred(id,true)
			else: load_world.call_deferred(),CONNECT_ONE_SHOT)
		GameAudio.play_song(document.event.Music)
	else:
		scene.configure(id,Campaign.state.car,Campaign.loadout(Campaign.state.car))
		result_recorded = false
		scene.result_ready.connect(record_result,CONNECT_ONE_SHOT)
		scene.finished.connect(finish_race,CONNECT_ONE_SHOT)
		GameAudio.play_song(str(Campaign.events[id].Music))
	Online.prepare_game(scene)
	add_child(scene)
	if not scene.loaded: await scene.playable
	await fade.fade(overlays,0.0,0.25)
	switching = false
	if toolkit:
		DebugTools.page="Race and AI"
		DebugTools.open()

## The Sunshine Cup from the casino causeway (roam/casino/sunshine_cup.gd). It runs like an
## editor track, pays its own prize and returns to free roam where the player left.
func start_casino_race() -> void:
	if switching: return
	switching = true
	var cup := preload("res://roam/casino/sunshine_cup.gd")
	var document := cup.document()
	if is_instance_valid(scene) and scene.has_method("remember"): scene.remember()
	var fade := preload("res://frontend/scene_fade.gd")
	await fade.fade(overlays,1.0,0.5)
	clear_scene()
	scene = load("res://race/race.tscn").instantiate()
	scene.configure_custom(document,Campaign.state.car,Campaign.loadout(Campaign.state.car))
	scene.result_ready.connect(cup.pay,CONNECT_ONE_SHOT)
	scene.finished.connect(func(outcome):
		if outcome.get("retry",false): start_casino_race.call_deferred()
		else: load_world.call_deferred(),CONNECT_ONE_SHOT)
	GameAudio.play_song(document.event.Music)
	var online := get_node_or_null("/root/Online")
	if online: online.prepare_game(scene)
	add_child(scene)
	if not scene.loaded: await scene.playable
	await fade.fade(overlays,0.0,0.25)
	switching = false

func launch_custom_track(document: Dictionary) -> void:
	var script := preload("res://frontend/editor/track_document.gd")
	if switching or not script.validate_race(document).is_empty(): return
	var online := get_node_or_null("/root/Online")
	if online and online.request_race("custom",document): return
	switching = true
	var copy = script.new()
	copy.reset(document.duplicate(true))
	copy.ensure_gates()
	if is_instance_valid(scene) and scene.has_method("remember"): scene.remember()
	var fade := preload("res://frontend/scene_fade.gd")
	await fade.fade(overlays,1.0,0.5)
	clear_scene()
	# Let queued roam physics bodies, audio voices and renderer instances retire
	# before allocating the race on the single-threaded Web runtime.
	if Online.enabled and OS.has_feature("web"):
		await get_tree().physics_frame
		await get_tree().process_frame
		await get_tree().process_frame
	scene = load("res://race/race.tscn").instantiate()
	var car := copy.player_car(Campaign.state.car)
	scene.configure_custom(copy.data,car,Campaign.loadout(car))
	scene.finished.connect(func(outcome):
		if outcome.get("retry",false): launch_custom_track.call_deferred(document)
		else: load_world.call_deferred(),CONNECT_ONE_SHOT)
	if online: online.prepare_game(scene)
	add_child(scene)
	if not scene.loaded: await scene.playable
	await fade.fade(overlays,0.0,0.25)
	switching = false

func record_result(result: Dictionary) -> void:
	if not result_recorded:
		result_recorded = true
		Campaign.complete(result)

func finish_race(result: Dictionary) -> void:
	record_result(result)
	if result.get("retry",false):
		start_race.call_deferred(result.track_id)
	elif result.has("next_track"):
		start_race.call_deferred(result.next_track)
	else:
		if str(Campaign.events.get(result.track_id,{}).get("Ticket","")).begins_with("Ticket"):
			Campaign.state.spawn = "TicketMaster%s_Marker" % Campaign.state.world
			Campaign.state.checkpoint = []
			Campaign.save()
		load_world.call_deferred()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and is_inside_tree():
		quit_game()

func quit_game() -> void:
	if quitting: return
	quitting = true
	if Campaign.playing and is_instance_valid(scene):
		if scene.has_method("remember"): scene.remember()
		else: Campaign.save()
	if Online.enabled: Online.stop()
	get_tree().paused = true
	for type in ["AudioStreamPlayer","AudioStreamPlayer3D"]:
		for voice in get_tree().root.find_children("*",type,true,false):
			voice.stop()
	await get_tree().create_timer(0.2,true,false,true).timeout
	get_tree().quit()


func _unhandled_input(event: InputEvent) -> void:
	if Online.typing: return
	if not event.is_action_pressed("open_track_editor") or (not Campaign.state.get("cheat_save",false) and Online.party.is_empty()):
		return
	if track_editor or sheet or menu_flying or switching:
		return
	var menu = pause_menu if is_instance_valid(pause_menu) else scene
	if not menu or not menu.has_method("show_page") or menu.page != "main":
		return
	get_viewport().set_input_as_handled()
	menu.suspend(true)
	var underlying: Array=[]
	var layers_before: Array=[]
	for node in [scene,menu]:
		if is_instance_valid(node) and not underlying.any(func(row):return row[0]==node):
			underlying.append([node,node.process_mode,node.visible])
			for layer in node.find_children("*","CanvasLayer",true,false):
				layers_before.append([layer,layer.visible])
				layer.hide()
			node.hide()
			node.process_mode=Node.PROCESS_MODE_DISABLED
	track_editor = load("res://frontend/editor/track_editor.tscn").instantiate()
	if interrupted_document:
		track_editor.doc = interrupted_document
		interrupted_document = null
	add_child(track_editor)
	track_editor.closed.connect(func():
		remove_child(track_editor)
		track_editor.queue_free()
		track_editor=null
		for row in layers_before:
			if is_instance_valid(row[0]): row[0].visible=row[1]
		for row in underlying:
			if is_instance_valid(row[0]):
				row[0].process_mode=row[1]
				row[0].visible=row[2]
		menu.suspend(false)
		menu.camera.make_current(),CONNECT_ONE_SHOT)

func import_br3() -> void:
	var dialog := FileDialog.new()
	dialog.title = "Select the Burnin' Rubber 3 completion save"
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.filters = PackedStringArray(["*.txt ; XBR3Data preference"])
	add_child(dialog)
	dialog.file_selected.connect(func(path: String):
		if preload("res://campaign/legacy_reward.gd").completed_br3(path):
			Campaign.add_unique(Campaign.state.cars,"Tank")
			Campaign.save()
			sheet.note("Tank unlocked in the Safe House.")
		else:
			sheet.note("This save does not contain the World Domination trophy.")
		dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered_ratio(0.75)
