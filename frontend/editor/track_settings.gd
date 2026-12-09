extends AcceptDialog

const Doc := preload("res://frontend/editor/track_document.gd")
signal applied(values: Dictionary, preset: String)
var fields := {}
var drivers := preload("res://frontend/editor/custom_drivers.gd").new()
var presets: Array = []
var preset := OptionButton.new()
var inner := GridContainer.new()
var error := Label.new()

func _ready() -> void:
	title="Track settings"
	ok_button_text="Apply"
	add_cancel_button("Cancel")
	dialog_hide_on_ok=false
	var scroll:=ScrollContainer.new()
	scroll.custom_minimum_size=Vector2(530,275)
	add_child(scroll)
	var page:=VBoxContainer.new()
	page.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	scroll.add_child(page)
	inner.columns=2
	inner.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	page.add_child(inner)
	field("Track title","Title",LineEdit.new())
	field("Briefing","Goal",LineEdit.new())
	choices("Game mode","GameMode",["Battle","Trial","Destroy"])
	choices("Opponent behaviour","EnemyBehavior",["Battle","BattleNoRespawn","RaceOnly"])
	choices("Friendly fire","AIFriendlyFire",["TRUE","FALSE"])
	field("Opponents (comma-separated)","Enemies",LineEdit.new())
	var add_enemy:=OptionButton.new()
	add_enemy.add_item("Add opponent…")
	var variants: Array=preload("res://race/data/loadouts.json").data.keys()
	variants.sort()
	for id in variants:
		if id!="Default": add_enemy.add_item(id)
	field("Vehicle presets","",add_enemy)
	add_enemy.item_selected.connect(func(index):
		if index>0:
			var text:String=fields.Enemies.text.strip_edges()
			fields.Enemies.text=(text+", " if not text.is_empty() else "")+add_enemy.get_item_text(index)
			add_enemy.select(0))
	choices("Player vehicle family","Vehicle",["Car","Boat","Plane","Helicopter"])
	for spec in [["Time limit (seconds)","Target"],["Prestige time (seconds)","PrestigeTarget"],["Prize ($)","PrizeMoney"]]:
		var value:=SpinBox.new()
		value.min_value=0 if spec[1]=="PrizeMoney" else 1
		value.max_value=9999999
		value.step=1 if spec[1]=="PrizeMoney" else 0.1
		field(spec[0],spec[1],value)
	field("HUD widgets","Interface",LineEdit.new())
	var music:Array=[]
	for path in ResourceLoader.list_directory("res://audio/music"):
		if path.ends_with(".mp3"): music.append(path.get_basename())
	music.sort()
	choices("Music","Music",music)
	field("Sky and fog preset","",preset)
	preset.add_item("Keep current sky and fog")
	var seen:={}
	for id in Doc.ENVIRONMENTS.data:
		var env:Dictionary=Doc.ENVIRONMENTS.data[id]
		var label:="%s / %s" % [env.region,env.sky]
		if not seen.has(label):
			seen[label]=id
	var labels:=seen.keys()
	labels.sort()
	for label in labels:
		preset.add_item(label)
		presets.append(seen[label])
	error.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	error.add_theme_color_override("font_color",Color("#ffbe79"))
	page.add_child(drivers)
	drivers.setup(fields.Enemies)
	page.add_child(error)
	fields.GameMode.item_selected.connect(func(index):
		var mode: String=fields.GameMode.get_item_text(index)
		var example: String={"Battle":"StreetLife1","Trial":"SpecialMissionTunnel","Destroy":"BossCity"}[mode]
		fields.Interface.text=Doc.EVENTS.data[example].Interface)
	confirmed.connect(commit)

func field(label: String, key: String, input: Control) -> void:
	var caption:=Label.new()
	caption.text=label
	inner.add_child(caption)
	input.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	inner.add_child(input)
	if not key.is_empty(): fields[key]=input

func choices(label: String, key: String, items: Array) -> void:
	var input:=OptionButton.new()
	for item in items: input.add_item(item)
	field(label,key,input)

func show_data(data: Dictionary) -> void:
	drivers.load_rows(data.event.get("CustomDrivers",{}))
	for key in fields:
		var value=data.event[key]
		var widget=fields[key]
		if widget is LineEdit: widget.text=str(value)
		elif widget is SpinBox: widget.value=float(value)/(1000.0 if key in ["Target","PrestigeTarget"] else 1.0)
		else:
			var found:bool=false
			for i in widget.item_count:
				if widget.get_item_text(i)==str(value):
					widget.select(i)
					found=true
					break
			if not found and str(value)!="":
				widget.add_item(str(value))
				widget.select(widget.item_count-1)
	preset.select(0)
	error.text=""
	popup_centered_clamped(Vector2i(595,375))

func commit() -> void:
	var row:={}
	for key in fields:
		var widget=fields[key]
		if widget is LineEdit: row[key]=widget.text.strip_edges()
		elif widget is SpinBox: row[key]=roundi(widget.value*(1000 if key in ["Target","PrestigeTarget"] else 1))
		else: row[key]=widget.get_item_text(widget.selected)
	if row.Title.is_empty():
		error.text="Enter a track title."
		return
	var ids: Array=preload("res://race/data/loadouts.json").data.keys()
	ids.append_array(drivers.rows.keys())
	var problem:=preload("res://race/custom_driver.gd").validate(drivers.rows)
	if not problem.is_empty():
		error.text=problem
		return
	row.CustomDrivers=drivers.rows.duplicate(true)
	var roster:=PackedStringArray()
	for name_id in str(row.Enemies).split(",",false):
		var id:=name_id.strip_edges()
		if not id in ids or id=="Default":
			error.text="Unknown opponent: "+id
			return
		roster.append(id)
	if roster.size()>12:
		error.text="Choose up to 12 opponents."
		return
	if row.GameMode=="Destroy" and roster.is_empty():
		error.text="A Destroy mission needs an opponent."
		return
	row.Enemies=", ".join(roster)
	applied.emit(row,presets[preset.selected-1] if preset.selected>0 else "")
	hide()
