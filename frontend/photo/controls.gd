extends PanelContainer

var book: TabContainer
var sliders := {}
var readouts := {}
var freeze_button: CheckButton
var note: Label

func build(mode) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	position = Vector2(9, 9)
	custom_minimum_size = Vector2(262, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.045, 0.055, 0.075, 0.94)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, 8)
	add_theme_stylebox_override("panel", style)
	add_theme_font_size_override("font_size", 13)
	var box := VBoxContainer.new()
	add_child(box)
	var header := HBoxContainer.new()
	box.add_child(header)
	var title := Label.new()
	title.text = "FREE CAMERA"
	title.add_theme_font_override("font", preload("res://frontend/fonts/Bebas.ttf"))
	title.add_theme_font_size_override("font_size", 23)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	button(header, "Exit", mode.close)
	book = TabContainer.new()
	box.add_child(book)

	var lens := page("Lens")
	slider(lens, "Field of view", 12, 120, 1, mode.camera.fov, mode.set_fov)
	slider(lens, "Roll", -180, 180, 1, rad_to_deg(mode.camera.rotation.z), mode.set_roll)
	slider(lens, "Focus (m)", 0.5, 300, 0.5, 12, mode.set_focus_distance)
	slider(lens, "Lens blur", 0, 5, 0.1, 0, mode.set_blur)
	button(lens, "Focus at screen centre", mode.focus_centre)
	var looks := page("Look")
	slider(looks, "Exposure (EV)", -3, 3, 0.05, 0, mode.grade_value.bind("exposure"))
	slider(looks, "Saturation", 0, 2, 0.05, 1, mode.grade_value.bind("saturation"))
	slider(looks, "Warmth", -1, 1, 0.05, 0, mode.grade_value.bind("warmth"))
	slider(looks, "Vignette", 0, 1, 0.05, 0, mode.grade_value.bind("vignette"))
	slider(looks, "Fog strength", 0, 1, 0.01, mode.camera.environment.fog_density if mode.camera.environment.fog_enabled else 0.0, mode.set_fog)
	slider(looks, "Fog end (m)", 10, 2000, 5, mode.camera.environment.fog_depth_end, mode.set_fog_end)
	var fog_row := HBoxContainer.new()
	looks.add_child(fog_row)
	var label := Label.new()
	label.text = "Fog colour"
	fog_row.add_child(label)
	var picker := ColorPickerButton.new()
	picker.custom_minimum_size.x = 60
	picker.color = mode.camera.environment.fog_light_color
	picker.edit_alpha = false
	picker.color_changed.connect(mode.set_fog_color)
	fog_row.add_child(picker)

	var motion := page("Motion")
	freeze_button = CheckButton.new()
	freeze_button.text = "Freeze simulation"
	freeze_button.button_pressed = mode.get_tree().paused
	freeze_button.disabled = mode.is_online()
	freeze_button.toggled.connect(mode.set_frozen)
	motion.add_child(freeze_button)
	if not mode.is_online(): slider(motion, "Time scale", 0.05, 3, 0.05, Engine.time_scale, mode.set_time_scale)
	slider(motion, "Fly speed (m/s)", 1, 150, 1, mode.fly_speed, mode.set_speed)
	var hud := CheckButton.new()
	hud.text = "Show game HUD"
	hud.toggled.connect(mode.show_hud)
	motion.add_child(hud)
	var marks := HBoxContainer.new()
	motion.add_child(marks)
	var recall := Button.new()
	recall.text = "Recall angle"
	recall.disabled = true
	button(marks, "Save angle", func(): mode.store_angle(); recall.disabled = false)
	recall.pressed.connect(mode.recall_angle)
	marks.add_child(recall)
	note = Label.new()
	note.add_theme_font_size_override("font_size", 12)
	note.text = "WASD fly · Q/E height · Shift fast\nRight drag look · Z/X roll · Wheel FOV\nSpace freeze · Tab hide · F12 capture"
	box.add_child(note)
	button(box, "Save photo", mode.capture)

func page(caption: String) -> VBoxContainer:
	var layout := VBoxContainer.new()
	layout.name = caption
	book.add_child(layout)
	return layout

func button(parent: Control, caption: String, action: Callable) -> void:
	var b := Button.new()
	b.text = caption
	b.pressed.connect(action)
	parent.add_child(b)

func slider(parent: Control, caption: String, low: float, high: float, step: float, initial: float, change: Callable) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var label := Label.new()
	label.text = caption
	label.add_theme_font_size_override("font_size",12)
	label.custom_minimum_size.x = 87
	row.add_child(label)
	var control := HSlider.new()
	control.custom_minimum_size.x = 79
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	control.min_value = low
	control.max_value = high
	control.step = step
	control.value = initial
	row.add_child(control)
	var value := Label.new()
	value.custom_minimum_size.x = 35
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.add_theme_font_size_override("font_size",12)
	row.add_child(value)
	sliders[caption] = control
	readouts[caption] = value
	control.value_changed.connect(func(v: float): sync(caption,v); change.call(v))
	sync(caption, control.value)

func sync(caption: String, value: float) -> void:
	sliders[caption].set_value_no_signal(value)
	readouts[caption].text = String.num(value, 2)
