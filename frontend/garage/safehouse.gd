extends Control
signal selected(id: String)
signal photo_changed(on: bool)
signal photo_turn(direction: float)
signal drive
signal exit_requested
const Fonts := preload("res://frontend/fonts/fonts.gd")
const ORDER := ["Name","Top speed","Handling","Armor","Acceleration"]
const METRICS := ["name","maxspeed","turngain","health","accgain"]
var cars: Array
var current: String
var specs := {}
var drawer := PanelContainer.new()
var query := LineEdit.new()
var order := OptionButton.new()
var family := OptionButton.new()
var rows := ItemList.new()
var ids := []
var title:=HBoxContainer.new()
var photo_button:=Button.new()
var drive_button:Button
var photo_mode:=false
var heading := Label.new()
var statistics := Label.new()

func open(id: String) -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter=MOUSE_FILTER_IGNORE
	cars=Campaign.garage_cars()
	for car in cars: specs[car]=preload("res://vehicles/vehicle_catalog.gd").resolve(car)
	current=id if id in cars else str(cars.front())
	add_child(title)
	title.set_anchors_and_offsets_preset(PRESET_CENTER_TOP)
	title.offset_left=-156
	title.offset_right=156
	title.offset_top=10
	title.alignment=BoxContainer.ALIGNMENT_CENTER
	button(title,"◀",cycle.bind(-1))
	title.add_child(heading)
	heading.custom_minimum_size.x=213
	heading.clip_text=true
	heading.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	heading.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_override("font",Fonts.DISPLAY)
	heading.add_theme_font_size_override("font_size",29)
	heading.add_theme_constant_override("outline_size",4)
	button(title,"▶",cycle.bind(1))
	add_child(statistics)
	statistics.set_anchors_and_offsets_preset(PRESET_TOP_RIGHT)
	statistics.offset_left=-156
	statistics.offset_right=-12
	statistics.offset_top=17
	statistics.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	statistics.add_theme_constant_override("outline_size",4)
	statistics.add_theme_font_override("font",Fonts.DISPLAY)
	statistics.add_theme_font_size_override("font_size",18)
	var foot:=HBoxContainer.new()
	add_child(foot)
	foot.set_anchors_and_offsets_preset(PRESET_BOTTOM_WIDE)
	foot.offset_left=14
	foot.offset_right=-14
	foot.offset_top=-40
	button(foot,"Exit",exit_requested.emit)
	photo_button.text="Photo mode"
	photo_button.toggle_mode=true
	foot.add_child(photo_button)
	photo_button.toggled.connect(set_photo)
	var spacer:=Control.new()
	spacer.size_flags_horizontal=SIZE_EXPAND_FILL
	foot.add_child(spacer)
	drive_button=button(foot,"Drive",drive.emit)
	add_child(drawer)
	drawer.position=Vector2(-216,61)
	drawer.size=Vector2(235,315)
	var columns:=HBoxContainer.new()
	drawer.add_child(columns)
	var box:=VBoxContainer.new()
	box.size_flags_horizontal=SIZE_EXPAND_FILL
	columns.add_child(box)
	var tag:=Label.new()
	tag.text="G\nA\nR\nA\nG\nE"
	tag.custom_minimum_size.x=18
	tag.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	tag.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	tag.add_theme_font_override("font",Fonts.DISPLAY)
	columns.add_child(tag)
	box.add_child(query)
	query.placeholder_text="Find a car…"
	query.text_changed.connect(func(_value): rebuild())
	query.text_submitted.connect(func(_value): query.release_focus())
	var filters:=HBoxContainer.new()
	box.add_child(filters)
	for pair in [[order,ORDER],[family,["All cars","BR4","BR3","BR5 HD"]]]:
		filters.add_child(pair[0])
		for item in pair[1]: pair[0].add_item(item)
		pair[0].item_selected.connect(func(_index): rebuild())
	box.add_child(rows)
	rows.size_flags_vertical=SIZE_EXPAND_FILL
	rows.item_selected.connect(func(i): choose(ids[i]))
	rebuild()
	choose(current)

func button(parent: Node, caption: String, action: Callable) -> Button:
	var b:=Button.new()
	b.text=caption
	b.pressed.connect(action)
	parent.add_child(b)
	return b

func rebuild() -> void:
	ids.clear()
	rows.clear()
	var term:=query.text.strip_edges().to_lower()
	for id in cars:
		var model: Dictionary=Campaign.models[id]
		var pack:=3 if model.get("br5",false) else (2 if model.get("br3",false) else 1)
		if family.selected>0 and family.selected!=pack: continue
		if not term.is_empty() and not (str(model.name)+" "+str(id)).to_lower().contains(term): continue
		ids.append(id)
	var key: String=METRICS[order.selected]
	ids.sort_custom(func(a,b):
		if key!="name" and specs[a][key]!=specs[b][key]: return float(specs[a][key])>float(specs[b][key])
		return str(Campaign.models[a].name).naturalnocasecmp_to(str(Campaign.models[b].name))<0)
	for id in ids: rows.add_item(Campaign.models[id].name)
	if current in ids: rows.select(ids.find(current))

func choose(id: String) -> void:
	current=id
	var spec: Dictionary=specs[id]
	var u: Dictionary=Campaign.setup_for(id).upgrades
	heading.text=Campaign.models[id].name
	statistics.text="TOP SPEED  %d KM/H\nHANDLING  %.2f\nARMOR  %d HP\nPRIMARY CLIPS  %d\nSECONDARY CLIPS  %d" % [roundi(float(spec.maxspeed)*3.6+int(u.engine)*3),float(spec.turngain)+int(u.handling)*0.05,float(spec.health)+int(u.armor)*50,u.primary,u.secondary]
	if id in ids:
		rows.select(ids.find(id))
		rows.ensure_current_is_visible()
	selected.emit(id)

func set_photo(on: bool) -> void:
	photo_mode=on
	photo_button.text="Back to garage" if on else "Photo mode"
	photo_button.tooltip_text="Hold A or D to rotate the car"
	title.visible=not on
	statistics.visible=not on
	drawer.visible=not on
	drive_button.visible=not on
	photo_changed.emit(on)

func cycle(step: int) -> void:
	if not cars.is_empty(): choose(cars[posmod(cars.find(current)+step,cars.size())])

func _input(event: InputEvent) -> void:
	if photo_mode or query.has_focus() or not is_visible_in_tree() or Online.typing: return
	if event is InputEventKey and event.pressed and event.keycode in [KEY_A,KEY_D,KEY_LEFT,KEY_RIGHT]:
		cycle(-1 if event.keycode in [KEY_A,KEY_LEFT] else 1)
		get_viewport().set_input_as_handled()

func _process(dt: float) -> void:
	if photo_mode:
		photo_turn.emit(0.0 if Online.typing else Input.get_axis("steer_left","steer_right"))
		return
	var open_now:=drawer.get_global_rect().grow(4).has_point(get_global_mouse_position()) or query.has_focus() or order.get_popup().visible or family.get_popup().visible
	drawer.position.x=lerpf(drawer.position.x,0.0 if open_now else 21.0-drawer.size.x,1-exp(-16*dt))
