extends Control

signal closed
const Doc := preload("res://frontend/editor/track_document.gd")
const Map := preload("res://frontend/editor/track_map.gd")
const Settings := preload("res://frontend/editor/track_settings.gd")
const CATEGORIES := ["Tile","Props","Pickups","Grid & finish","Waypoint"]
var doc := Doc.new()
var dock := PanelContainer.new()
var library_tabs := TabContainer.new()
var dock_background: StyleBoxFlat
var inspector_background: StyleBoxFlat
var tree := Tree.new()
var advanced := VBoxContainer.new()
var prop_fields := {}
var locked := CheckButton.new()
var play_menu := MenuButton.new()
var file_menu := MenuButton.new()
var preferences := AcceptDialog.new()
var prefs := ConfigFile.new()
var copy_buffer := {}
var rebuilding_tree := false
var tree_dirty := true
var sky_on := false
var collaboration
var tile_sessions:=preload("tile_sessions.gd").new()
var tile_workspace
var placing_preset:Dictionary={}
var presets:=preload("tile_presets.gd").new()
var tile_tabs:=TabBar.new()
var modify_tile:=Button.new()
var map: Map
var desk: PanelContainer
var heading: Label
var status: Label
var coords: Label
var shelf: ItemList
var search: LineEdit
var path_choice: OptionButton
var join: CheckBox
var snap: OptionButton
var selection := {}
var decorative: CheckBox
var current_label: Label
var numbers := {}
var changing := false
var settings: Settings
var opener: AcceptDialog
var open_list: ItemList
var open_filter: LineEdit
var files: Array=[]
var list_original := true
var confirm: ConfirmationDialog
var pending := Callable()
var race
var return_bar: CanvasLayer
var play_host: SubViewportContainer
var previous_music := ""
var toolbox: VBoxContainer
var edit_row: HBoxContainer
var selected_tool: Button
var snapshots: Button
var redo_button: Button

func _ready() -> void:
	if not Campaign.state.get("cheat_save",false) and Online.party.is_empty():
		closed.emit.call_deferred()
		queue_free()
		return
	map=Map.new()
	decorative=CheckBox.new()
	desk=PanelContainer.new()
	heading=Label.new()
	status=Label.new()
	coords=Label.new()
	shelf=preload("asset_shelf.gd").new()
	shelf.author=self
	search=LineEdit.new()
	path_choice=OptionButton.new()
	join=CheckBox.new()
	snap=OptionButton.new()
	current_label=Label.new()
	settings=Settings.new()
	opener=AcceptDialog.new()
	open_list=ItemList.new()
	open_filter=LineEdit.new()
	confirm=ConfirmationDialog.new()
	toolbox=VBoxContainer.new()
	edit_row=HBoxContainer.new()
	var skin:=Theme.new()
	skin.default_font_size=12
	theme=skin
	add_child(desk)
	desk.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var body:=VBoxContainer.new()
	body.add_theme_constant_override("separation",3)
	desk.add_child(body)
	var bar:=HBoxContainer.new()
	body.add_child(bar)
	file_menu.text="File"
	bar.add_child(file_menu)
	for title in ["New track","Open original…","Open saved…","Save","Save as…","Copy track JSON","Open clipboard JSON","Return to menu","Preferences…","Delete saved track…"]:
		file_menu.get_popup().add_item(title)
	file_menu.get_popup().id_pressed.connect(file_action)
	var views:=MenuButton.new()
	views.text="View"
	bar.add_child(views)
	for item in ["Grid","AI route","Props and markers"]:
		views.get_popup().add_check_item(item)
		views.get_popup().set_item_checked(views.get_popup().item_count-1,true)
	views.get_popup().id_pressed.connect(func(i):
		var pop:=views.get_popup()
		var on:=not pop.is_item_checked(i)
		pop.set_item_checked(i,on)
		match i:
			0: map.show_grid=on
			1: map.show_route=on
			2: map.show_props=on
		map.sync())
	heading.add_theme_font_override("font",preload("res://frontend/fonts/Bebas.ttf"))
	heading.add_theme_font_size_override("font_size",21)
	heading.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	heading.size_flags_horizontal=SIZE_EXPAND_FILL
	bar.add_child(heading)
	selected_tool=button("Select",select_mode,"V · Select, Shift-drag to box select")
	bar.add_child(selected_tool)
	bar.add_child(button("Move",func(): select_mode();map.gizmo.rebuild(false),"Translate selection"))
	bar.add_child(button("Rotate",func(): select_mode();map.gizmo.rebuild(true),"Rotate selection"))
	snapshots=button("↶",undo,"Undo · Ctrl+Z")
	redo_button=button("↷",redo,"Redo · Ctrl+Shift+Z")
	bar.add_child(snapshots)
	bar.add_child(redo_button)
	for step in [0,1,5,25,125,250]: snap.add_item("Snap off" if step==0 else "%d m"%step,step)
	bar.add_child(snap)
	snap.item_selected.connect(func(i):map.snap_size=snap.get_item_id(i))
	bar.add_child(button("Track data",func():settings.show_data(doc.data)))
	var sky:=button("Sky",func(): sky_on=not sky_on;map.set_environment_preview(sky_on),"Preview track environment")
	sky.toggle_mode=true
	bar.add_child(sky)
	bar.add_child(play_menu)
	play_menu.text="Play ▾"
	play_menu.get_popup().about_to_popup.connect(update_play_choices)
	play_menu.get_popup().id_pressed.connect(func(i):
		if i==2 and collaboration: collaboration.vote()
		else: playtest(i==1))
	var center:=Control.new()
	center.size_flags_vertical=SIZE_EXPAND_FILL
	body.add_child(center)
	map.doc=doc
	map.preview_origin=placement_position
	map.size_flags_vertical=SIZE_EXPAND_FILL
	center.add_child(map)
	map.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	build_dock(center)
	setup_preferences()
	map.map_clicked.connect(place)
	map.moved.connect(move_to)
	map.selected.connect(select)
	map.group_selected.connect(select_many)
	map.transformed.connect(transform_group)
	map.hovered.connect(func(v):coords.text="X %.0f   Y %.1f   Z %.0f" % [v.x,v.y,v.z])
	var footer:=HBoxContainer.new()
	var strip:=PanelContainer.new()
	strip.add_theme_stylebox_override("panel",panel_style(0.50))
	center.add_child(strip)
	strip.set_anchors_and_offsets_preset(PRESET_BOTTOM_WIDE)
	strip.offset_top=-20
	strip.add_child(footer)
	status.size_flags_horizontal=SIZE_EXPAND_FILL
	status.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	footer.add_child(status)
	coords.text="X 0   Y 0   Z 0"
	footer.add_child(coords)
	add_child(settings)
	settings.applied.connect(apply_metadata)
	setup_opener()
	add_child(confirm)
	confirm.confirmed.connect(func():
		if pending.is_valid(): pending.call()
		pending=Callable())
	if doc.data.is_empty(): doc.open_original("StreetLife1")
	change_category("Tile")
	select_mode()
	reset_view()
	collaboration=preload("party_workspace.gd").new()
	add_child(collaboration)
	tile_sessions.editor=self
	tile_sessions.party=collaboration
	collaboration.bind(self)
	call_deferred("initial_frame")
	get_viewport().gui_focus_changed.connect(on_focus)
	for window in [settings,opener,confirm,preferences]: window.gui_focus_changed.connect(on_focus)
	var fade:=ColorRect.new()
	add_child(fade)
	fade.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	fade.color=Color.BLACK
	fade.mouse_filter=MOUSE_FILTER_IGNORE
	var tween:=create_tween()
	tween.tween_property(fade,"modulate:a",0.0,0.32)
	tween.tween_callback(fade.queue_free)

func initial_frame() -> void:
	map.frame_all()
	map.grab_focus()
	message("Click to select · Shift-click to add · Shift-drag to box select · Wheel to zoom")

func button(text: String, action: Callable, hint: String="") -> Button:
	var b:=Button.new()
	b.text=text
	b.tooltip_text=hint
	b.pressed.connect(action)
	return b

func add_label(parent: Control, text: String) -> Label:
	var l:=Label.new()
	l.text=text
	parent.add_child(l)
	return l

func make_inspector() -> void:
	toolbox.name="Inspector"
	current_label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	toolbox.add_child(current_label)
	modify_tile.text="Modify tile…"
	modify_tile.pressed.connect(func():
		if doc.valid(selection) and selection.kind=="Tile": tile_sessions.join(doc.properties(selection).tile_uid))
	toolbox.add_child(modify_tile)
	var grid:=GridContainer.new()
	grid.columns=2
	toolbox.add_child(grid)
	for axis in ["X","Y","Z","Pitch","Yaw","Roll"]:
		add_label(grid,axis)
		var n:=SpinBox.new()
		n.allow_greater=true
		n.allow_lesser=true
		n.min_value=-100000
		n.max_value=100000
		n.step=0.1
		n.size_flags_horizontal=SIZE_EXPAND_FILL
		grid.add_child(n)
		numbers[axis]=n
		n.value_changed.connect(func(_v):edit_pose())
	decorative.text="Decorative (no collision)"
	decorative.tooltip_text="Apply to all selected track tiles"
	decorative.toggled.connect(func(on):
		if changing: return
		doc.begin_edit()
		for item in map.items:
			if item.kind=="Tile": doc.data.layout.tiles[item.index][2]=on
		updated())
	advanced.add_child(decorative)
	toolbox.add_child(edit_row)
	edit_row.add_child(button("Duplicate",duplicate_selection,"Ctrl+D"))
	edit_row.add_child(button("Delete",delete_selection,"Delete"))
	locked.text="🔒  Lock viewport selection"
	toolbox.add_child(locked)
	locked.toggled.connect(func(on):apply_property("locked",on))
	var toggle:=button("Advanced ▸",func():advanced.visible=not advanced.visible)
	toolbox.add_child(toggle)
	toolbox.add_child(advanced)
	advanced.hide()
	build_prop_fields()


func change_category(id: String) -> void:
	map.category=id
	placing_preset={}
	tile_tabs.visible=id=="Tile"
	map.placement_edits={}
	map.asset=""
	map.tool="Place" if id=="Waypoint" else "Select"
	var spacing:=250 if id=="Tile" else 1
	for i in snap.item_count:
		if snap.get_item_id(i)==spacing: snap.select(i)
	map.snap_size=spacing
	populate_assets()
	fill_paths()
	refresh_toolbar()

func populate_assets() -> void:
	shelf.clear()
	var assets: Array=[]
	match map.category:
		"Tile": assets=presets.items.keys() if tile_tabs.current_tab==1 else Doc.CATALOG.data.tiles.keys()
		"Props": assets=Doc.CATALOG.data.props
		"Pickups": assets=Doc.CATALOG.data.pickups
		"Grid & finish": assets=Doc.CATALOG.data.markers.duplicate();assets.append("AI waypoint")
		"Waypoint": assets=["AI waypoint"]
	for id: String in assets:
		if search.text.is_empty() or id.to_lower().contains(search.text.to_lower()):
			shelf.add_item(id)

func fill_paths() -> void:
	path_choice.clear()
	var is_tile:=map.category=="Tile" and not map.asset.is_empty()
	path_choice.visible=is_tile
	join.visible=is_tile
	if is_tile and Doc.CATALOG.data.tiles.has(map.asset):
		for route_id in Doc.CATALOG.data.tiles[map.asset].routes:
			path_choice.add_item(route_id)
	path_choice.add_item("No waypoints")
	path_choice.set_item_metadata(path_choice.item_count-1,"none")

func select_mode() -> void:
	map.tool="Select"
	map.update_ghost()
	refresh_toolbar()

func refresh_toolbar() -> void:
	selected_tool.modulate=Color("#8be3c6") if map.tool=="Select" else Color.WHITE
	map.update_ghost()
	refresh_inspector()

func refresh_inspector() -> void:
	changing=true
	var has:=doc.valid(selection)
	var inspect_selection:=map.tool=="Select" and has
	var at:=map.selection_center() if inspect_selection else Vector3(0,map.placement_y,0)
	current_label.text=selection_name() if inspect_selection else ("Place "+map.asset if map.tool=="Place" else "Select an item on the map")
	for axis in numbers:
		numbers[axis].editable=inspect_selection or axis in ["Y","Yaw"]
	numbers.X.value=at.x
	numbers.Y.value=at.y
	numbers.Z.value=at.z
	var orient:=doc.orientation(selection).get_euler() if inspect_selection else Vector3(0,deg_to_rad(map.placement_yaw),0)
	numbers.Pitch.value=rad_to_deg(orient.x)
	numbers.Yaw.value=rad_to_deg(orient.y)
	numbers.Roll.value=rad_to_deg(orient.z)
	locked.visible=inspect_selection
	locked.set_pressed_no_signal(inspect_selection and bool(doc.properties(selection).get("locked",false)))
	refresh_prop_fields(inspect_selection and selection.kind=="Marker" and selection.id in Doc.CATALOG.data.props)
	modify_tile.visible=inspect_selection and map.items.size()==1 and selection.kind=="Tile"
	var tiles:=map.items.filter(func(item):return item.kind=="Tile") if has else []
	decorative.visible=inspect_selection and not tiles.is_empty()
	if decorative.visible:
		var all_on:=tiles.all(func(item):return bool(doc.data.layout.tiles[item.index][2]))
		var any_on:=tiles.any(func(item):return bool(doc.data.layout.tiles[item.index][2]))
		decorative.button_pressed=all_on
		decorative.text="Decorative (mixed)" if any_on and not all_on else "Decorative (no collision)"
	if inspect_selection and map.items.size()>1: current_label.text="%d items selected" % map.items.size()
	edit_row.visible=inspect_selection
	changing=false

func selection_name() -> String:
	match selection.get("kind",""):
		"Tile": return doc.data.layout.tiles[selection.index][0]
		"Waypoint": return "Waypoint %d" % (int(selection.index)+1)
		_: return selection.get("id","")

func edit_pose() -> void:
	if changing: return
	if map.tool=="Select" and doc.valid(selection):
		doc.begin_edit()
		var origin:=map.selection_center()
		doc.transform_items(map.items,origin,Vector3(numbers.X.value,numbers.Y.value,numbers.Z.value)-origin,Basis.from_euler(Vector3(deg_to_rad(numbers.Pitch.value),deg_to_rad(numbers.Yaw.value),deg_to_rad(numbers.Roll.value)))*doc.orientation(selection).inverse())
		updated()
	else:
		map.placement_y=numbers.Y.value
		map.placement_yaw=numbers.Yaw.value
		map.update_ghost()

func select(sel: Dictionary) -> void:
	select_many([sel] if doc.valid(sel) else [])

func select_many(items: Array) -> void:
	map.items=items.filter(doc.valid)
	var sel: Dictionary=map.items.back() if not map.items.is_empty() else {}
	selection=sel
	map.selection=sel
	map.refresh_view()
	refresh_inspector()
	if doc.valid(sel):
		message(selection_name()+"  ·  Drag to move · Inspector for coordinates")

func placement_position(at: Vector3) -> Vector3:
	if map.category=="Tile":
		var route_name:=path_choice.get_item_text(path_choice.selected) if path_choice.selected>=0 else ""
		return doc.tile_origin(map.asset,at,map.placement_yaw,route_name,join.button_pressed,true)
	at.y=doc.route_elevation(at)
	return at

func place(at: Vector3, insert: bool=false) -> void:
	if map.category!="Waypoint" and map.asset.is_empty(): return
	doc.begin_edit()
	var sel:Dictionary
	at=placement_position(at)
	match map.category:
		"Tile":
			var route_name:=path_choice.get_item_text(path_choice.selected) if path_choice.selected>=0 else ""
			sel=doc.place_tile(map.asset,at,map.placement_yaw,route_name,join.button_pressed,true)
			if not map.placement_edits.is_empty(): doc.properties(sel,true).modification=map.placement_edits.duplicate(true)
			if placing_preset.has("decorative"): doc.data.layout.tiles[sel.index][2]=placing_preset.decorative
		"Waypoint":
			var after: int=selection.index if insert and selection.get("kind")=="Waypoint" else -1
			sel=doc.place_waypoint(at,after)
		_: sel=doc.place_marker(map.asset,at,map.placement_yaw)
	select(sel)
	if collaboration: collaboration.edited_until=Time.get_ticks_msec()+550
	updated()
	message("Placed "+selection_name()+" · Click to place another, V to select")

func transform_group(delta: Vector3, turn: Basis) -> void:
	if map.items.is_empty(): return
	doc.begin_edit()
	doc.transform_items(map.items,map.selection_center(),delta,turn)
	if collaboration: collaboration.edited_until=Time.get_ticks_msec()+550
	updated()

func move_to(sel: Dictionary, at: Vector3) -> void:
	doc.begin_edit()
	doc.transform_items(map.items if sel in map.items else [sel],doc.position_of(sel),at-doc.position_of(sel),Basis.IDENTITY)
	if collaboration: collaboration.edited_until=Time.get_ticks_msec()+550
	updated()

func rotate_by(amount: float) -> void:
	if map.tool=="Select" and doc.valid(selection):
		if selection.kind=="Waypoint" and map.items.size()==1: return
		doc.begin_edit()
		doc.transform_items(map.items,map.selection_center(),Vector3.ZERO,Basis(Vector3.UP,deg_to_rad(amount)))
		updated()
	else:
		map.placement_yaw=wrapf(map.placement_yaw+amount,-180,180)
		map.update_ghost()
		refresh_inspector()
		message("Placement angle %d°" % roundi(map.placement_yaw))

func duplicate_selection() -> void:
	if not doc.valid(selection): return
	if map.items.size()==1 and selection.kind=="Marker" and (str(selection.id).ends_with("Start_Object") or selection.id=="FinishLine_Object"):
		message("This grid or finish marker is unique. Drag it to move it.")
		return
	doc.begin_edit()
	var step:=250.0 if selection.kind=="Tile" else maxf(1,map.snap_size)
	select_many(doc.duplicate_items(map.items,Vector3(step,0,0)))
	updated()

func delete_selection() -> void:
	if not doc.valid(selection): return
	doc.begin_edit()
	if map.items.any(func(k):return k.kind=="Tile" and tile_sessions.rooms.has(doc.properties(k).get("tile_uid",""))):
		doc.undo_stack.pop_back()
		message("This tile is being edited.")
		return
	doc.erase_items(map.items)
	select({})
	updated()

func reverse_route() -> void:
	if doc.data.layout.route.size()<2: return
	doc.begin_edit()
	doc.data.layout.route.reverse()
	doc.data.layout.route_tiles.reverse()
	for id in ["Player1Start_Object","FinishLine_Object","AI1Start_Object","AI2Start_Object","AI3Start_Object","AI4Start_Object"]:
		doc.data.layout.markers.erase(id)
	doc.ensure_gates()
	select({})
	updated()
	message("Route reversed. Starting grid and finish use the new direction.")

func updated() -> void:
	doc.ensure_tile_ids()
	tree_dirty=true
	map.sync()
	refresh_inspector()
	refresh_heading()
	if collaboration: collaboration.changed()

func refresh_heading() -> void:
	heading.text=("%s%s" % [doc.data.event.Title," *" if doc.changed() else ""])
	heading.tooltip_text=heading.text
	snapshots.disabled=doc.undo_stack.is_empty()
	redo_button.disabled=doc.redo_stack.is_empty()

func undo() -> void:
	if not doc.undo_stack.is_empty() and not tile_sessions.compatible(doc.undo_stack.back()):message("Finish editing open tiles before undoing their placement.");return
	if doc.undo():
		select({})
		updated()

func redo() -> void:
	if not doc.redo_stack.is_empty() and not tile_sessions.compatible(doc.redo_stack.back()):message("Finish editing open tiles before replacing their placement.");return
	if doc.redo():
		select({})
		updated()

func reset_view() -> void:
	select({})
	updated()
	map.frame_all()

func apply_metadata(values: Dictionary,preset: String) -> void:
	doc.begin_edit()
	doc.data.event.merge(values,true)
	if not preset.is_empty():
		doc.data.environment=Doc.ENVIRONMENTS.data[preset].duplicate(true)
		doc.data.event.Skybox=doc.data.environment.sky
		doc.data.event.Assets=doc.data.environment.region
		doc.data.environment.reference=""
	updated()
	if sky_on: map.set_environment_preview(true)
	message("Track settings updated")

func save_document() -> void:
	var issue:=doc.save_track()
	if issue.is_empty(): refresh_heading()
	message("Saved "+doc.filename.get_file() if issue.is_empty() else issue)

func message(text: String) -> void:
	status.text=text
	status.tooltip_text=text

func file_action(i: int) -> void:
	if not tile_sessions.rooms.is_empty() and i in [0,1,2,6,9]: message("Finish editing open tiles before replacing the track.");return
	if collaboration and not collaboration.can_replace() and i in [0,1,2,6,9]: return
	match i:
		9:
			if doc.filename.get_base_dir()!=Doc.DIRECTORY or not FileAccess.file_exists(doc.filename):
				message("Only a saved custom track can be deleted.")
				return
			var filename:=doc.filename
			pending=func():
				if collaboration and not collaboration.can_replace(): return
				if DirAccess.remove_absolute(filename)!=OK: message("Could not delete "+filename.get_file());return
				doc.filename=""
				message("Deleted "+filename.get_file()+". The open layout is still editable.")
			confirm.dialog_text="Delete the saved file “%s”?"%filename.get_file()
			confirm.ok_button_text="Delete"
			confirm.popup_centered()
		8: preferences.popup_centered()
		0: guard(func():doc.new_track();reset_view();message("Choose a tile in the library to begin"))
		1: show_files(true)
		2: show_files(false)
		3: save_document()
		4:
			doc.filename=""
			save_document()
		5:
			DisplayServer.clipboard_set(JSON.stringify(doc.data,"  "))
			message("Copied the editable track JSON")
		6:
			var parsed=JSON.parse_string(DisplayServer.clipboard_get())
			var issue:=Doc.validate(parsed)
			if not issue.is_empty(): message(issue); return
			guard(func():doc.reset(parsed);reset_view();message("Opened track from clipboard"))
		7: guard(func():closed.emit())

func guard(action: Callable) -> void:
	if not doc.changed():
		action.call()
		return
	pending=action
	confirm.dialog_text="Discard unsaved changes to “%s”?" % doc.data.event.Title
	confirm.ok_button_text="Discard changes"
	confirm.popup_centered()

func setup_opener() -> void:
	add_child(opener)
	opener.ok_button_text="Open"
	opener.add_cancel_button("Cancel")
	opener.dialog_hide_on_ok=false
	var list_body:=VBoxContainer.new()
	list_body.custom_minimum_size=Vector2(430,230)
	opener.add_child(list_body)
	open_filter.placeholder_text="Find a track…"
	list_body.add_child(open_filter)
	open_filter.text_changed.connect(func(_t):filter_files())
	open_list.size_flags_vertical=SIZE_EXPAND_FILL
	list_body.add_child(open_list)
	open_list.item_activated.connect(func(_i):open_selected())
	opener.confirmed.connect(open_selected)

func show_files(original: bool) -> void:
	list_original=original
	files.clear()
	opener.title="Open original course" if original else "Open saved track"
	if original:
		for id in Doc.EVENTS.data:
			if id.begins_with("World") or not FileAccess.file_exists(Doc.World.layout_path(id)): continue
			files.append([id,str(Doc.EVENTS.data[id].Title)+"   ·   "+id])
	else:
		var dir:=DirAccess.open(Doc.DIRECTORY)
		if dir:
			for file in dir.get_files():
				if file.ends_with(".json"):
					var path:=Doc.DIRECTORY+"/"+file
					var contents:=Doc.parse_json(path)
					files.append([path,str(contents.get("event",{}).get("Title",file))+"   ·   "+file])
	files.sort_custom(func(a,b):return a[1]<b[1])
	open_filter.text=""
	filter_files()
	opener.popup_centered_clamped(Vector2i(490,325))
	open_filter.grab_focus()

func filter_files() -> void:
	open_list.clear()
	for entry in files:
		if open_filter.text.is_empty() or str(entry[1]).to_lower().contains(open_filter.text.to_lower()):
			open_list.add_item(entry[1])
			open_list.set_item_metadata(open_list.item_count-1,entry[0])
	opener.get_ok_button().disabled=open_list.item_count==0
	if open_list.item_count>0: open_list.select(0)

func open_selected() -> void:
	if collaboration and not collaboration.can_replace(): return
	var chosen:=open_list.get_selected_items()
	if chosen.is_empty(): return
	var id: String=open_list.get_item_metadata(chosen[0])
	var original:=list_original
	opener.hide()
	guard(func():
		if original: doc.open_original(id)
		else:
			var value:=Doc.parse_json(id)
			var issue:=Doc.validate(value)
			if not issue.is_empty():
				message(issue)
				return
			doc.reset(value,id)
		reset_view()
		message("Opened "+str(doc.data.event.Title)))

func playtest(quick_start := false, shared := false) -> void:
	if is_instance_valid(tile_workspace):return
	if (not Campaign.state.get("cheat_save",false) and Online.party.is_empty()) or is_instance_valid(race): return
	if doc.data.layout.tiles.is_empty() or not doc.has_route():
		message("Place a driveable tile and at least two distinct waypoints to playtest.")
		return
	var copy:=Doc.new()
	copy.reset(doc.data.duplicate(true))
	copy.ensure_gates()
	desk.hide()
	var car:=copy.player_car(str(Campaign.state.get("car","Bullet350")))
	if quick_start:
		if not doc.valid(selection):
			desk.show()
			message("Select a tile, prop or waypoint to start here.")
			return
		copy.quick_grid(selection)
	race=preload("res://race/race.tscn").instantiate()
	race.configure_custom(copy.data,car)
	race.quick_start=quick_start
	race.finished.connect(func(_result):end_test.call_deferred())
	previous_music=GameAudio.track
	play_host=SubViewportContainer.new()
	play_host.stretch=true
	add_child(play_host)
	play_host.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var game_view:=SubViewport.new()
	game_view.own_world_3d=true
	game_view.add_to_group("editor_playtest_viewport")
	play_host.add_child(game_view)
	if shared: Online.prepare_game(race)
	game_view.add_child(race)
	return_bar=CanvasLayer.new()
	return_bar.layer=20
	add_child(return_bar)
	var leave:=button("← Editor  F5",end_test,"Return to the layout without changing campaign progress")
	return_bar.add_child(leave)
	leave.position=Vector2(6,6)
	leave.add_theme_font_size_override("font_size",11)

func end_test() -> void:
	if not is_instance_valid(race): return
	if PhotoMode.camera: PhotoMode.close()
	remove_child(play_host)
	play_host.queue_free()
	race=null
	return_bar.queue_free()
	desk.show()
	if collaboration: collaboration.return_from_test()
	if not previous_music.is_empty(): GameAudio.play_song(previous_music)
	map.refresh_camera()
	map.grab_focus()
	message("Returned from playtest")

func _input(event: InputEvent) -> void:
	if not is_node_ready() or not event is InputEventKey or not event.pressed or event.echo: return
	if is_instance_valid(race):
		if event.keycode==KEY_F5:
			get_viewport().set_input_as_handled()
			end_test()
		return
	if not is_instance_valid(desk) or not desk.is_visible_in_tree() or settings.visible or preferences.visible or opener.visible or confirm.visible: return
	var focus:=get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit: return
	var ctrl:bool=event.ctrl_pressed or event.meta_pressed
	match event.keycode:
		KEY_S:
			if ctrl: save_document()
			else: return
		KEY_Z:
			if not ctrl: return
			if event.shift_pressed: redo()
			else: undo()
		KEY_Y:
			if ctrl: redo()
			else: return
		KEY_C:
			if not ctrl: return
			copy_items()
		KEY_D:
			if ctrl: duplicate_selection()
			else: return
		KEY_LEFT,KEY_RIGHT,KEY_UP,KEY_DOWN:
			if not doc.valid(selection) or map.tool!="Select": return
			var axis:=Vector3.ZERO
			match event.keycode:
				KEY_LEFT: axis=Vector3.LEFT
				KEY_RIGHT: axis=Vector3.RIGHT
				KEY_UP: axis=Vector3.FORWARD
				KEY_DOWN: axis=Vector3.BACK
			move_to(selection,doc.position_of(selection)+axis*maxf(1.0,map.snap_size)*(10.0 if event.shift_pressed else 1.0))
		KEY_DELETE: delete_selection()
		KEY_R: rotate_by(-90 if event.shift_pressed else 90)
		KEY_V:
			if ctrl: paste_items()
			else: select_mode()
		KEY_F: map.frame_selection()
		KEY_F5: playtest(event.shift_pressed)
		KEY_ESCAPE: file_action(7)
		_: return
	get_viewport().set_input_as_handled()

func panel_style(alpha: float) -> StyleBoxFlat:
	var style:=StyleBoxFlat.new()
	style.bg_color=Color(0.045,0.055,0.067,alpha)
	for side in [SIDE_LEFT,SIDE_RIGHT]: style.set_content_margin(side,5)
	return style

func build_dock(parent: Control) -> void:
	parent.add_child(dock)
	dock.set_anchors_and_offsets_preset(PRESET_RIGHT_WIDE)
	dock.offset_bottom=-22
	dock_background=panel_style(0.58)
	dock.add_theme_stylebox_override("panel",dock_background)
	var split:=VSplitContainer.new()
	dock.add_child(split)
	var upper:=Control.new()
	upper.size_flags_vertical=SIZE_EXPAND_FILL
	split.add_child(upper)
	upper.add_child(library_tabs)
	library_tabs.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var browser:=VBoxContainer.new()
	browser.name="Browser"
	library_tabs.add_child(browser)
	var cat:=HBoxContainer.new()
	browser.add_child(cat)
	for entry in [["▧","Tiles","Tile"],["◇","Props","Props"],["✦","Pickups","Pickups"],["⚑","Race","Grid & finish"]]:
		var b:=button(entry[0],change_category.bind(entry[2]),entry[1])
		b.size_flags_horizontal=SIZE_EXPAND_FILL
		cat.add_child(b)
	presets.refresh()
	tile_tabs.add_tab("Original tiles")
	tile_tabs.add_tab("Custom tiles")
	browser.add_child(tile_tabs)
	tile_tabs.tab_changed.connect(func(i):
		if i==1: presets.refresh()
		change_category("Tile"))
	search.placeholder_text="Filter assets"
	search.clear_button_enabled=true
	browser.add_child(search)
	search.text_changed.connect(func(_t):populate_assets())
	shelf.size_flags_vertical=SIZE_EXPAND_FILL
	browser.add_child(shelf)
	shelf.item_clicked.connect(func(i,_at,mb):
		if mb!=MOUSE_BUTTON_LEFT: return
		placing_preset={}
		map.asset=shelf.get_item_text(i)
		map.placement_edits={}
		if map.category=="Tile" and tile_tabs.current_tab==1:
			var preset:Dictionary=presets.items[map.asset]
			placing_preset=preset
			map.asset=preset.base
			map.placement_edits=preset.edits.duplicate(true)
		if map.category in ["Grid & finish","Waypoint"]: map.category="Waypoint" if map.asset=="AI waypoint" else "Grid & finish"
		map.tool="Place"
		fill_paths()
		for j in path_choice.item_count:
			if path_choice.get_item_text(j)==placing_preset.get("guide",""):path_choice.select(j)
		refresh_toolbar())
	browser.add_child(path_choice)
	join.text="Join last route endpoint"
	browser.add_child(join)
	join.toggled.connect(func(_on):map.update_ghost())
	path_choice.item_selected.connect(func(_i):map.update_ghost())
	tree.name="Objects"
	tree.hide_root=true
	tree.select_mode=Tree.SELECT_MULTI
	library_tabs.add_child(tree)
	tree.multi_selected.connect(func(_node,_col,_on): tree_selection.call_deferred())
	var scroll:=ScrollContainer.new()
	scroll.size_flags_vertical=SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	var inspector_panel:=PanelContainer.new()
	inspector_background=panel_style(0.10)
	inspector_panel.add_theme_stylebox_override("panel",inspector_background)
	inspector_panel.size_flags_vertical=SIZE_EXPAND_FILL
	split.add_child(inspector_panel)
	inspector_panel.add_child(scroll)
	toolbox.size_flags_horizontal=SIZE_EXPAND_FILL
	scroll.add_child(toolbox)
	make_inspector()
	dock.offset_left=0
	dock.offset_right=220

func _process(delta: float) -> void:
	if not desk or not desk.visible: return
	var x:float=dock.get_parent().get_local_mouse_position().x
	var edge:float=dock.get_parent().size.x
	var hovered:bool=not map.orbit and x>=minf(edge-16,dock.position.x) and x<=edge
	var focus:=get_viewport().gui_get_focus_owner()
	if focus is LineEdit and dock.is_ancestor_of(focus): hovered=true
	var pinned:=doc.valid(selection)
	var width:=clampf(edge*0.29,210,345)
	var target:float=-width if hovered or pinned else 0
	dock.offset_left=lerpf(dock.offset_left,target,1-exp(-15*delta))
	dock.offset_right=dock.offset_left+width
	dock_background.bg_color.a=0.0 if pinned and not hovered else 0.58
	inspector_background.bg_color.a=0.50 if pinned and not hovered else 0.06
	library_tabs.visible=hovered or not pinned
	dock.modulate.a=lerpf(dock.modulate.a,0.42 if pinned and not hovered else 1.0,1-exp(-12*delta))
	if tree_dirty and tree.is_visible_in_tree():
		rebuild_tree()
		tree_dirty=false

func rebuild_tree() -> void:
	rebuilding_tree=true
	var folded:={}
	var previous:=tree.get_root()
	if previous:
		for branch in previous.get_children(): folded[branch.get_text(0)]=branch.collapsed
	tree.clear()
	var root:=tree.create_item()
	var parents: Array=[]
	for i in doc.data.layout.tiles.size():
		var branch:=tree.create_item(root)
		branch.set_text(0,"%03d  %s"%[i+1,doc.data.layout.tiles[i][0]])
		branch.set_metadata(0,Doc.key("Tile",i))
		branch.collapsed=folded.get(branch.get_text(0),true)
		parents.append(branch)
	for id in doc.data.layout.markers:
		for i in doc.data.layout.markers[id].size():
			var key:=Doc.key("Marker",i,id)
			var owner_index:=Doc.nearest_tile(doc.position_of(key),doc.data.layout.tiles)
			var child:=tree.create_item(parents[owner_index] if owner_index>=0 else root)
			child.set_text(0,id+"  "+str(i+1))
			child.set_metadata(0,key)
	for i in doc.data.layout.route.size():
		var index:=int(doc.data.layout.route_tiles[i])
		var child:=tree.create_item(parents[index] if index>=0 and index<parents.size() else root)
		child.set_text(0,"AI waypoint "+str(i+1))
		child.set_metadata(0,Doc.key("Waypoint",i))
	rebuilding_tree=false

func tree_selection() -> void:
	if rebuilding_tree: return
	var list: Array=[]
	var node:=tree.get_next_selected(null)
	while node:
		var key=node.get_metadata(0)
		if key is Dictionary: list.append(key)
		node=tree.get_next_selected(node)
	select_mode()
	select_many(list)

func update_play_choices() -> void:
	var pop:=play_menu.get_popup()
	pop.clear()
	pop.add_item("From start",0)
	if doc.valid(selection): pop.add_item("From here",1)
	if collaboration and collaboration.active(): pop.add_item("Together",2)

func build_prop_fields() -> void:
	for field in ["scale_x","scale_y","scale_z","material","health","indestructible","impact_break","mass","pinned","explosive","explosion_radius","explosion_damage","death_effect","death_sound"]:
		var row:=HBoxContainer.new()
		advanced.add_child(row)
		var title:=add_label(row,field.capitalize())
		title.size_flags_horizontal=SIZE_EXPAND_FILL
		var input: Control
		if field in ["indestructible","explosive","impact_break","pinned"]:
			var c:=CheckBox.new()
			c.toggled.connect(func(on):apply_property(field,on))
			input=c
		elif field in ["death_sound","material","death_effect"]:
			var line:=LineEdit.new()
			line.custom_minimum_size.x=75
			line.text_submitted.connect(func(value):apply_property(field,value))
			input=line
		else:
			var spin:=SpinBox.new()
			spin.min_value=0.01 if field.begins_with("scale") else 0
			spin.max_value=100 if field.begins_with("scale") else 1000000
			spin.step=0.01
			spin.value_changed.connect(func(v):apply_property(field,v))
			input=spin
		row.add_child(input)
		prop_fields[field]=input

func refresh_prop_fields(show_props: bool) -> void:
	var values: Dictionary={}
	if show_props:
		values=preload("res://worlds/props.json").data.get(selection.id,{}).duplicate()
		values.merge(preload("res://race/data/destructibles.json").data.get(selection.id,{}),true)
		values.indestructible=not values.has("health")
		values.merge(doc.properties(selection),true)
		var blast: Dictionary=preload("res://race/data/blasts.json").data.get(values.get("death_effect","Default"),preload("res://race/data/blasts.json").data.Default)
		values.merge({"explosion_radius":blast.outer_radius,"explosion_damage":blast.blast_damage},false)
	for field: String in prop_fields:
		var control=prop_fields[field]
		control.get_parent().visible=show_props
		if not show_props: continue
		if field.begins_with("scale"): control.value=values.get("scale",[1,1,1])["xyz".find(field.right(1))]
		elif control is LineEdit: control.text=str(values.get(field,""))
		elif control is CheckBox: control.set_pressed_no_signal(values.get(field,false))
		else: control.value=float(values.get(field,0))

func apply_property(field: String,value) -> void:
	if changing or map.items.is_empty(): return
	var edited:=false
	for item in map.items:
		if (field!="locked" and (item.kind!="Marker" or item.id not in Doc.CATALOG.data.props)): continue
		var options:=doc.properties(item).duplicate(true)
		if field.begins_with("scale"):
			var factor: Array=options.get("scale",[1,1,1]).duplicate()
			factor["xyz".find(field.right(1))]=value
			options.scale=factor
		else:
			options[field]=value
			if field=="indestructible" and not value and not preload("res://race/data/destructibles.json").data.has(item.id) and not options.has("health"): options.health=20.0
		if not Doc.valid_properties(options,item.kind=="Tile"): continue
		if not edited: doc.begin_edit()
		edited=true
		doc.properties(item,true).merge(options,true)
	if edited: updated()

func setup_preferences() -> void:
	add_child(preferences)
	preferences.title="Editor preferences"
	prefs.load("user://track_editor.cfg")
	var fields:=VBoxContainer.new()
	preferences.add_child(fields)
	var carry:=CheckBox.new()
	carry.text="Move attached props with tiles"
	carry.button_pressed=prefs.get_value("fly","carry",true)
	doc.carry_props=carry.button_pressed
	fields.add_child(carry)
	carry.toggled.connect(func(on):doc.carry_props=on;prefs.set_value("fly","carry",on);prefs.save("user://track_editor.cfg"))
	for field in ["fly_speed","fast_speed"]:
		var row:=HBoxContainer.new()
		fields.add_child(row)
		add_label(row,"Fly speed (m/s)" if field=="fly_speed" else "Shift speed (m/s)")
		var spin:=SpinBox.new()
		spin.min_value=1
		spin.max_value=2000
		spin.value=prefs.get_value("fly",field,map.get(field))
		map.set(field,spin.value)
		row.add_child(spin)
		spin.value_changed.connect(func(v):map.set(field,v);prefs.set_value("fly",field,v);prefs.save("user://track_editor.cfg"))

func on_focus(control: Control) -> void:
	if control is LineEdit and is_ancestor_of(control) and not control.has_meta("release_enter"):
		control.set_meta("release_enter",true)
		control.text_submitted.connect(func(_text):control.release_focus.call_deferred())

func copy_items() -> void:
	if not doc.valid(selection): return
	var payload:=Doc.new()
	payload.new_track()
	var tiles:={}
	for item in doc.expanded_selection(map.items):
		if item.kind=="Tile":
			tiles[item.index]=payload.data.layout.tiles.size()
			payload.data.layout.tiles.append(doc.entries(item)[item.index].duplicate(true))
	for item in doc.expanded_selection(map.items):
		var row: Array=doc.entries(item)[item.index].duplicate(true)
		if item.kind=="Marker":
			if not payload.data.layout.markers.has(item.id): payload.data.layout.markers[item.id]=[]
			payload.data.layout.markers[item.id].append(row)
		elif item.kind=="Waypoint":
			payload.data.layout.route.append(row)
			payload.data.layout.route_tiles.append(tiles.get(int(doc.data.layout.route_tiles[item.index]),-1))
	copy_buffer={"layout":payload.data.layout,"center":Doc.xyz(map.selection_center())}
	message("Copied selection")

func paste_items() -> void:
	if copy_buffer.is_empty(): return
	doc.begin_edit()
	var shift:=map.hover_point-Doc.vector(copy_buffer.center) if map.mouse_here else Vector3(maxf(1,map.snap_size),0,0)
	var layout: Dictionary=copy_buffer.layout
	var tile_base:int=doc.data.layout.tiles.size()
	var placed: Array=[]
	for source in layout.tiles:
		var row: Array=source.duplicate(true)
		row[1]=Doc.xyz(Doc.vector(row[1])+shift)
		placed.append(Doc.key("Tile",doc.data.layout.tiles.size()))
		doc.data.layout.tiles.append(row)
	for id in layout.markers:
		for source in layout.markers[id]:
			var pos:=Doc.vector(source)+shift
			var item:=doc.place_marker(id,pos,0)
			doc.entries(item)[item.index]=Doc.xyz(pos)+source.slice(3)
			placed.append(item)
	for i in layout.route.size():
		var item:=doc.place_waypoint(Doc.vector(layout.route[i])+shift)
		if layout.route[i].size()>3: doc.entries(item)[item.index].append(layout.route[i][3].duplicate())
		var owner_index:=int(layout.route_tiles[i])
		if owner_index>=0: doc.data.layout.route_tiles[item.index]=tile_base+owner_index
		placed.append(item)
	select_mode()
	select_many(placed)
	updated()

func show_tile_workspace(uid: String,room: Dictionary) -> void:
	if is_instance_valid(tile_workspace):return
	tile_workspace=preload("tile_workspace.gd").new()
	tile_workspace.editor=self
	tile_workspace.tile=room.base
	tile_workspace.uid=uid
	tile_workspace.edits=room.edits.duplicate(true)
	desk.hide()
	add_child(tile_workspace)

func leave_tile_workspace() -> void:
	if not is_instance_valid(tile_workspace):return
	var uid:String=tile_workspace.uid
	var old=tile_workspace
	tile_workspace=null
	for avatar in collaboration.avatars.values():
		for node in avatar:
			if node.get_parent()!=map.viewport3d:node.reparent(map.viewport3d,false)
	old.hide()
	old.queue_free()
	desk.show()
	message("Returned to track. Edits apply when the last tile editor leaves.")
	if tile_tabs.current_tab==1:populate_assets()
	var i:=doc.find_tile(uid)
	if i>=0:select(Doc.key("Tile",i))
	tile_sessions.leave(uid)
	map.grab_focus()

func tile_message(value:String):
	if is_instance_valid(tile_workspace):tile_workspace.note.text=value
	else:message(value)

func tile_pose(uid:String) -> Transform3D:
	var i:=doc.find_tile(uid)
	if i<0:return Transform3D.IDENTITY
	var t:Array=doc.data.layout.tiles[i]
	return Transform3D(Doc.tile_basis(t),Doc.vector(t[1]))
