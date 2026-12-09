extends ColorRect

## Common modal sheet for briefings, purchases and campaign records.
signal closed
var stack := VBoxContainer.new()
const Fonts := preload("res://frontend/fonts/fonts.gd")
var record_page := false
var heading := Label.new()
var foot := HBoxContainer.new()

func _ready() -> void:
	color = Color(0.025,0.033,0.04,0.87)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.position = Vector2(82,24)
	panel.size = Vector2(636,402)
	var paper := StyleBoxFlat.new()
	paper.bg_color = Color("#e7ddc6")
	paper.border_color = Color("#a99570")
	paper.set_border_width_all(3)
	for side in [SIDE_LEFT,SIDE_RIGHT]:
		paper.set_content_margin(side,22)
	paper.set_content_margin(SIDE_TOP,12)
	paper.set_content_margin(SIDE_BOTTOM,12)
	panel.add_theme_stylebox_override("panel",paper)
	add_child(panel)
	var column := VBoxContainer.new()
	panel.add_child(column)
	column.add_child(heading)
	heading.add_theme_color_override("font_color", Color("#33291d"))
	heading.add_theme_font_size_override("font_size",25)
	column.add_child(HSeparator.new())
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(stack)
	column.add_child(foot)
	foot.alignment = BoxContainer.ALIGNMENT_END

func clear(title: String) -> void:
	record_page = title.to_lower() in ["stats","achievements"]
	heading.add_theme_font_override("font",Fonts.RECORDS if record_page else Fonts.DISPLAY)
	heading.text = title.to_upper()
	for box in [stack,foot]:
		for child in box.get_children():
			box.remove_child(child)
			child.queue_free()

func note(content: String) -> Label:
	var l := Label.new()
	l.text = content
	l.add_theme_font_override("font",Fonts.RECORDS if record_page else Fonts.BODY)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override("font_color",Color("#382f24"))
	l.add_theme_font_size_override("font_size",16)
	stack.add_child(l)
	return l

func action(caption: String, callback: Callable, parent: Node = null, enabled := true) -> Button:
	var b := Button.new()
	b.text = caption
	b.add_theme_font_override("font",Fonts.DISPLAY)
	b.disabled = not enabled
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for state in ["normal","disabled","hover","pressed"]:
		var bg := StyleBoxFlat.new()
		bg.bg_color = {"normal":Color("#413a31"), "disabled":Color("#847e73"), "hover":Color("#92501e"), "pressed":Color("#ad5e17")}[state]
		bg.set_content_margin(SIDE_LEFT,11)
		bg.set_content_margin(SIDE_RIGHT,11)
		bg.set_content_margin(SIDE_TOP,4)
		bg.set_content_margin(SIDE_BOTTOM,4)
		b.add_theme_stylebox_override(state,bg)
	b.add_theme_font_size_override("font_size",15)
	(parent if parent else stack).add_child(b)
	b.mouse_entered.connect(func(): GameAudio.sfx("Rollover_SFX", -19))
	b.pressed.connect(func(): GameAudio.sfx("Select_SFX"); callback.call())
	return b

func back() -> void:
	action("Back",func(): closed.emit(),foot)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		closed.emit()

