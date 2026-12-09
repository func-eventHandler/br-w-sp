extends VBoxContainer

## Common controls for live values. Selecting an item returns the source ID.
func heading(caption: String) -> void:
	var title := Label.new()
	title.text = caption
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.add_theme_font_override("font",preload("res://frontend/fonts/Bebas.ttf"))
	title.add_theme_font_size_override("font_size",20)
	add_child(title)

func row(caption: String) -> HBoxContainer:
	var line := HBoxContainer.new()
	var label := Label.new()
	label.text = caption
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = 68
	label.add_theme_font_size_override("font_size",12)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(label)
	add_child(line)
	return line

func number(caption: String, initial: float, low: float, high: float, step: float, apply: Callable) -> SpinBox:
	var box := SpinBox.new()
	box.min_value = low
	box.max_value = high
	box.step = step
	box.value = initial
	box.custom_minimum_size.x = 98
	row(caption).add_child(box)
	box.value_changed.connect(apply)
	return box

func pick(caption: String, items: Array, current: String, apply: Callable) -> OptionButton:
	var choice := OptionButton.new()
	choice.fit_to_longest_item = false
	choice.custom_minimum_size.x = 135
	choice.clip_text = true
	for item in items: choice.add_item(str(item))
	choice.select(items.find(current))
	row(caption).add_child(choice)
	choice.item_selected.connect(func(index: int): apply.call(choice.get_item_text(index)))
	return choice

func check(caption: String, initial: bool, apply: Callable) -> CheckButton:
	var control := CheckButton.new()
	control.text = caption
	control.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	control.button_pressed = initial
	add_child(control)
	control.toggled.connect(apply)
	return control

func button(caption: String, apply: Callable) -> Button:
	var control := Button.new()
	control.text = caption
	add_child(control)
	control.pressed.connect(apply)
	return control

func vector(caption: String, point: Vector3, apply: Callable) -> void:
	heading(caption)
	var fields: Array[SpinBox] = []
	for i in 3:
		var box := number(["X","Y","Z"][i],point[i],-100000,100000,0.1,func(_v): pass)
		fields.append(box)
	button("Apply "+caption.to_lower(),func(): apply.call(Vector3(fields[0].value,fields[1].value,fields[2].value)))

func color(caption: String, initial: Color, apply: Callable) -> void:
	var picker := ColorPickerButton.new()
	picker.color = initial
	picker.edit_alpha = false
	picker.custom_minimum_size = Vector2(94,21)
	row(caption).add_child(picker)
	picker.color_changed.connect(apply)

