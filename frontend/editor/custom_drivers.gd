extends VBoxContainer

const Driver := preload("res://race/custom_driver.gd")
var rows := {}
var roster: LineEdit
var selected := ""
var list := OptionButton.new()
var fields := GridContainer.new()
var delete_button := Button.new()

func setup(opponents: LineEdit) -> void:
	roster=opponents
	var bar:=HBoxContainer.new()
	add_child(bar)
	var add:=Button.new()
	add.text="Add custom AI"
	bar.add_child(add)
	add.pressed.connect(add_driver)
	list.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	bar.add_child(list)
	list.item_selected.connect(func(i): selected=list.get_item_metadata(i); rebuild())
	delete_button.text="Remove"
	bar.add_child(delete_button)
	delete_button.pressed.connect(remove_driver)
	fields.columns=2
	add_child(fields)

func load_rows(value: Dictionary) -> void:
	rows=value.duplicate(true)
	selected=""
	rebuild()

func add_driver() -> void:
	if rows.size()>=12: return
	var n:=1
	while rows.has("CustomAI%d"%n): n+=1
	selected="CustomAI%d"%n
	rows[selected]=Driver.preset("Bullet350")
	var old:=roster.text.strip_edges()
	roster.text=(old+", " if old else "")+selected
	rebuild()

func remove_driver() -> void:
	if not rows.erase(selected): return
	var ids:=PackedStringArray()
	for id in roster.text.split(",",false):
		if id.strip_edges()!=selected: ids.append(id.strip_edges())
	roster.text=", ".join(ids)
	selected=""
	rebuild()

func field(caption: String, control: Control) -> void:
	var label:=Label.new()
	label.text=caption
	fields.add_child(label)
	control.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	fields.add_child(control)

func choice(key: String, caption: String, values: Array) -> void:
	var input:=OptionButton.new()
	for item in values: input.add_item(str(item))
	input.select(values.find(rows[selected][key]))
	field(caption,input)
	input.item_selected.connect(func(i):
		if key=="model":
			rows[selected]=Driver.preset(values[i])
			rebuild.call_deferred()
		else: rows[selected][key]=values[i])

func rebuild() -> void:
	list.clear()
	list.add_item("Choose a custom driver…")
	list.set_item_metadata(0,"")
	for id in rows:
		list.add_item("%s   /   %s"%[id,rows[id].model])
		list.set_item_metadata(list.item_count-1,id)
		if id==selected: list.select(list.item_count-1)
	for child in fields.get_children():
		fields.remove_child(child)
		child.queue_free()
	delete_button.disabled=not rows.has(selected)
	if delete_button.disabled: return
	Driver.Catalog.read_tables()
	var models:=Driver.Catalog.models.keys()
	models.sort()
	choice("model","Vehicle preset",models)
	for slot in ["primary","secondary"]: choice(slot,slot.capitalize()+" weapon",Driver.choices_for(slot))
	choice("behavior","Driving / combat logic",Driver.BEHAVIORS)
	choice("friendly_fire","AI friendly fire",["Inherit","On","Off"])
	for key in Driver.NUMBERS:
		var spec:Array=Driver.NUMBERS[key]
		var spin:=SpinBox.new()
		spin.min_value=spec[1]
		spin.max_value=spec[2]
		spin.step=spec[3]
		spin.value=rows[selected][key]
		field(spec[0],spin)
		spin.value_changed.connect(func(v): rows[selected][key]=v)
	for key in ["rubberband","unlimited_primary","unlimited_secondary"]:
		var check:=CheckButton.new()
		check.button_pressed=rows[selected][key]
		field(key.capitalize().replace("_"," "),check)
		check.toggled.connect(func(on): rows[selected][key]=on)
