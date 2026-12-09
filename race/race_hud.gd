extends "res://frontend/cast_graphics.gd"

const Fonts := preload("res://frontend/fonts/fonts.gd")
var race
var counters := preload("res://frontend/weapon_counters.gd").new()
var controls := HBoxContainer.new()
var result_sent := false
var result_page: Control
var pause_page: Control

func setup(owner_race) -> void:
	race = owner_race
	add_child(counters)
	counters.hide()
	add_child(controls)
	controls.position = Vector2(130,387)
	controls.size = Vector2(540,44)
	controls.alignment = BoxContainer.ALIGNMENT_CENTER
	controls.add_theme_constant_override("separation",20)

func sprite(key: String, variant := "", tint := Color.WHITE) -> void:
	if parts.has(key):
		shapes.append({"key":key,"resource":key if variant.is_empty() else variant,"color":tint})

func digits(prefix: String, value: String, font := "Digital", tint := Color.WHITE) -> void:
	for i in value.length():
		sprite(prefix+str(i+1),"InterfaceNumbers"+font+value.substr(i,1),tint)

func _process(_delta: float) -> void:
	counters.visible=is_instance_valid(race) and race.stage=="racing" and not race.paused and Online.hud_mode=="on" and "Weapons" in race.event.Interface
	if counters.visible: counters.set_loadout(race.arena.rigs.get(race.player,[]))

func _draw() -> void:
	if not race or race.paused:
		return
	shapes.clear()
	if race.stage=="racing" and Online.hud_mode=="off": return
	if race.stage != "results":
		sprite("InterfaceOverlay","InterfaceOverlayNitro" if race.player and race.player.boost_seconds > 0 else "InterfaceOverlayDeFreeze")
	match race.stage:
		"briefing":
			sprite("InterfaceStatusBodyBackground","",Color(1,1,1,0.78))
			sprite("InterfaceStatusHeaderBackGround")
		"countdown":
			sprite("InterfaceCountDown","InterfaceNumbersWhite"+str(clampi(ceili(race.phase_time),1,3)))
		"racing":
			var widgets: String = race.event.Interface
			if Online.hud_mode=="minimal": widgets = widgets.replace("Weapons","").replace("Keys","")
			if "Speedometer" in widgets:
				sprite("InterfaceSpeedometer")
				digits("InterfaceSpeedometerCounterPosition","%03d" % clampi(int(absf(race.player.speed_mps)*3.6),0,999))
			if "Keys" in widgets:
				sprite("InterfaceKeys")
			if "Position" in widgets:
				sprite("InterfacePositionLeftBar")
				sprite("InterfacePositionHeader")
				sprite("InterfacePositionSlash")
				sprite("InterfacePositionCounterPlayer","InterfaceNumbersWhite"+str(race.rank))
				sprite("InterfacePositionCounterTotal","InterfaceNumbersWhite"+str(race.competitor_count()))
			if "Targets" in widgets:
				sprite("InterfaceTargetsLeftBar")
				sprite("InterfaceTargetsHeader")
				sprite("InterfaceTargetsSlash")
				digits("InterfaceTargetsCounterPlayer","%02d" % race.kills,"White")
				digits("InterfaceTargetsCounterTotal","%02d" % (race.cars.size()-1),"White")
			if "Timer" in widgets:
				var timer: float = race.elapsed if race.event.GameMode == "Battle" else race.time_left()
				var ms := maxi(0,int(timer*1000))
				var tint := Color("#ff6262") if ms < 10000 and race.event.GameMode != "Battle" else Color.WHITE
				sprite("InterfaceTimer")
				sprite("InterfaceNumbersDigital:","",tint)
				digits("InterfaceTimerPosition","%d%02d%03d" % [int(ms/60000)%10,int(ms/1000)%60,ms%1000],"Digital",tint)
			if race.elapsed < 2.0:
				sprite("InterfaceCountDown","InterfaceCountDownGo")
		"finished":
			draw_rect(Rect2(0,0,800,450),Color(0,0,0,0.3))
			sprite("Finished")
	super._draw()
	match race.stage:
		"briefing":
			center_text(str(race.event.Title).to_upper(),Vector2(199,101),408,30,Color.WHITE)
			draw_multiline_string(Fonts.BODY,Vector2(205,145),str(race.event.Goal),HORIZONTAL_ALIGNMENT_CENTER,395,16,4,Color.BLACK)
		"racing":
			if "Position" in race.event.Interface:
				draw_large_position("InterfacePositionCounterPlayer",race.rank)
				draw_large_position("InterfacePositionCounterTotal",race.competitor_count())
			if race.notice_time > 0.0:
				center_text(race.notice,Vector2(200,130),400,20,Color.WHITE)

# The original atlas reserves one digit per field. Pack two original glyphs
# into that same space when an online starting grid has ten or more drivers.
func draw_large_position(key: String, value: int) -> void:
	if value < 10: return
	var box := bounds(key,"InterfaceNumbersWhite0")
	var text := str(value)
	var width := box.size.x / text.length()
	for index in text.length():
		var id := "InterfaceNumbersWhite" + text[index]
		var glyph := bounds(key,id)
		var squeeze := Vector2(width/maxf(0.01,glyph.size.x),1)
		var at := Vector2(box.position.x + width*index,glyph.position.y)
		var xform := Transform2D(0,squeeze,0,at-glyph.position*squeeze)
		draw_mesh(sprite_mesh(id),ATLAS,xform * placement(key))

func center_text(value: String, pos: Vector2, width: float, pixels: int, color: Color) -> void:
	draw_string(Fonts.DISPLAY,pos,value,HORIZONTAL_ALIGNMENT_CENTER,width,pixels,color)

func clear_buttons() -> void:
	for child in controls.get_children():
		controls.remove_child(child)
		child.queue_free()

func make_button(label: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = label
	button.add_theme_font_override("font",Fonts.DISPLAY)
	button.custom_minimum_size = Vector2(150,40)
	button.pressed.connect(callback)
	controls.add_child(button)
	return button

func show_pause(value: bool) -> void:
	if is_instance_valid(pause_page):
		pause_page.queue_free()
		pause_page = null
	if value:
		pause_page = preload("res://race/pause_page.gd").new()
		add_child(pause_page)
		pause_page.present(race)
	queue_redraw()

func show_results(stamped := false) -> void:
	clear_buttons()
	clear_result_page()
	var page := preload("res://race/results.gd").new()
	add_child(page)
	result_page = page
	page.retry.connect(return_result.bind(true))
	page.next.connect(ticket_office.bind(""))
	page.returned.connect(return_result.bind(false))
	page.present(race,stamped)
	queue_redraw()

func clear_result_page() -> void:
	if is_instance_valid(result_page):
		remove_child(result_page)
		result_page.queue_free()
	result_page = null

func ticket_office(chosen: String) -> void:
	clear_result_page()
	var board := preload("res://frontend/ticket_board.gd").new()
	board.after_race = true
	board.chosen_id = chosen
	board.chosen.connect(ticket_office)
	board.departed.connect(func(id: String):
		race.result.next_track = id
		return_result(false))
	board.back.connect(show_results.bind(true))
	board.returned.connect(return_result.bind(false))
	result_page = board
	add_child(board)

func return_result(retry: bool) -> void:
	if result_sent:
		return
	result_sent = true
	race.result.retry = retry
	race.finished.emit(race.result)
