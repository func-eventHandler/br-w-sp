extends CanvasLayer

const Fields := preload("res://frontend/debug/fields.gd")
const Pointer := preload("res://frontend/debug/pointer_tools.gd")
const VehicleTools := preload("res://frontend/debug/vehicle_tools.gd")
const SceneTools := preload("res://frontend/debug/scene_tools.gd")
var game
var car
var hub := false
var pointer = Pointer.new()
var vehicles = VehicleTools.new()
var scene_tools = SceneTools.new()
var dock: PanelContainer
var tabs: OptionButton
var scroll: ScrollContainer
var form
var status: Label
var page := "Vehicle"
var saved_cursor := Input.MOUSE_MODE_VISIBLE
var bindings := {}

func _ready() -> void:
	layer = 80
	process_mode = Node.PROCESS_MODE_ALWAYS
	pointer.tool=self
	vehicles.tool=self
	scene_tools.tool=self
	get_viewport().gui_focus_changed.connect(_focus_changed)

func _suppress_weapon_click(event: InputEvent) -> void:
	if not event is InputEventMouseButton or not event.pressed: return
	# Weapons poll Input during physics; accepting a GUI event only stops event propagation.
	for action: StringName in [&"fire_primary", &"fire_secondary"]:
		if event.is_action_pressed(action):
			Input.action_release(action)

func _watch_tool_window(node: Node) -> void:
	# Option lists and colour pickers receive clicks in their own Viewport.
	if node is Window and dock.is_ancestor_of(node):
		node.window_input.connect(_suppress_weapon_click)

func _input(event: InputEvent) -> void:
	if dock and event is InputEventMouseButton and event.pressed:
		var local := dock.get_global_transform_with_canvas().affine_inverse() * Vector2(event.position)
		if Rect2(Vector2.ZERO, dock.size).has_point(local) or pointer.mode != "" or pointer.dragging:
			_suppress_weapon_click(event)
	if Online.typing: return
	if event.is_action_pressed("show_toolkit") and not (get_viewport().gui_get_focus_owner() is LineEdit):
		if dock: close()
		elif not open(): return
		get_viewport().set_input_as_handled()
	elif dock and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		if get_viewport().gui_get_focus_owner() is LineEdit: get_viewport().gui_release_focus()
		elif pointer.mode != "": pointer.tool_mode("")
		else: close()
		get_viewport().set_input_as_handled()
	elif dock and pointer.dragging and event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		pointer.release_drag()
		get_viewport().set_input_as_handled()
	elif dock and pointer.dragging and event is InputEventMouseMotion:
		pointer.drag(event.position)
		get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if dock and pointer.mode != "" and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		pointer.click(event.position)
		get_viewport().set_input_as_handled()

func open() -> bool:
	if not Campaign.state.get("cheat_save",false) or PhotoMode.camera: return false
	var camera := get_viewport().get_camera_3d()
	if not camera: return false
	for candidate in get_tree().get_nodes_in_group("br4_gameplay"):
		if candidate.is_ancestor_of(camera) and candidate.can_process():
			game=candidate
			break
	if not is_instance_valid(game): return false
	hub = game.has_method("remember")
	if (hub and game.suspended) or (not hub and (game.paused or game.stage == "results")):
		game = null
		return false
	car = game.car if hub else game.player
	if car.aiming_special(): return false
	game.tree_exiting.connect(close,CONNECT_ONE_SHOT)
	saved_cursor = Input.mouse_mode
	if is_instance_valid(car.chase_camera) and car.chase_camera.owns_pointer:
		car.chase_camera.release_aim_pointer()
		saved_cursor=Input.MOUSE_MODE_VISIBLE
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	dock = PanelContainer.new()
	get_tree().node_added.connect(_watch_tool_window)
	add_child(dock)
	dock.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	dock.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	dock.offset_left = -286
	dock.offset_right = -5
	dock.offset_top = 6
	dock.offset_bottom = -6
	var style := StyleBoxFlat.new()
	style.bg_color=Color("#17202bf5")
	for side in [SIDE_LEFT,SIDE_RIGHT,SIDE_TOP,SIDE_BOTTOM]: style.set_content_margin(side,9)
	dock.add_theme_stylebox_override("panel",style)
	var layout := VBoxContainer.new()
	dock.add_child(layout)
	var top := HBoxContainer.new()
	layout.add_child(top)
	var title := Label.new()
	title.text="DEBUG TOOLKIT"
	title.add_theme_font_override("font",preload("res://frontend/fonts/Bebas.ttf"))
	title.add_theme_font_size_override("font_size",22)
	title.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	top.add_child(title)
	var exit := Button.new()
	exit.text="Close [U]"
	exit.pressed.connect(close)
	top.add_child(exit)
	tabs=OptionButton.new()
	layout.add_child(tabs)
	var sections := ["Vehicle","Camera","Weapons","World","Props","Cheats","Experimental"]
	sections.insert(2,"Race and AI")
	if not hub and is_instance_valid(game.defense): sections.insert(3,"Core Defense")
	for name_id in sections: tabs.add_item(name_id)
	if not page in sections: page="Vehicle"
	tabs.select(sections.find(page))
	tabs.item_selected.connect(func(i): page=tabs.get_item_text(i); pointer.tool_mode(""); refresh())
	scroll=ScrollContainer.new()
	scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	layout.add_child(scroll)
	status=Label.new()
	status.add_theme_font_size_override("font_size",12)
	status.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(status)
	refresh()
	return true

func refresh() -> void:
	if not dock: return
	dock.offset_left = -316 if page=="Weapons" else -286
	if form and is_instance_valid(form):
		scroll.remove_child(form)
		form.queue_free()
	form=Fields.new()
	form.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	scroll.add_child(form)
	match page:
		"Vehicle": vehicles.vehicle(form)
		"Camera": vehicles.camera(form)
		"Weapons": vehicles.weapons(form)
		"World": scene_tools.environment(form)
		"Props": scene_tools.props(form)
		"Race and AI": scene_tools.race(form)
		"Core Defense": scene_tools.core_defense(form)
		"Cheats": scene_tools.cheats(form)
		"Experimental": scene_tools.experimental(form)

func _focus_changed(control: Control) -> void:
	if dock and control is LineEdit and dock.is_ancestor_of(control):
		if bindings.is_empty():
			for action in PhotoMode.GAME_ACTIONS:
				if action == &"ui_accept" or not InputMap.has_action(action): continue
				bindings[action]=InputMap.action_get_events(action)
				Input.action_release(action)
				InputMap.action_erase_events(action)
	else: _restore_bindings()

func _restore_bindings() -> void:
	for action in bindings:
		for event in bindings[action]: InputMap.action_add_event(action,event)
	bindings.clear()

func close() -> void:
	if not dock: return
	get_tree().node_added.disconnect(_watch_tool_window)
	pointer.release_drag()
	pointer.mode=""
	pointer.selected=null
	_restore_bindings()
	if is_instance_valid(game) and game.tree_exiting.is_connected(close):
		game.tree_exiting.disconnect(close)
	dock.hide()
	dock.queue_free()
	dock=null
	form=null
	Input.mouse_mode = saved_cursor
	if is_instance_valid(car) and car.spec.family == "Planes":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if car.flight_mouse and Campaign.cheat("mouse_flight") else Input.MOUSE_MODE_VISIBLE
	if is_instance_valid(car) and car.is_inside_tree() and is_instance_valid(car.chase_camera):
		car.chase_camera.sync_aim_pointer()
	game=null
	car=null

