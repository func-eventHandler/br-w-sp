extends CanvasLayer

const Fonts := preload("res://frontend/fonts/fonts.gd")
const MarkerInterface := preload("res://frontend/marker_interface.gd")
var stars := preload("res://roam/pursuit/stars.gd").new()
var wallet := Label.new()
var counters := preload("res://frontend/weapon_counters.gd").new()
var art := preload("res://frontend/cast_graphics.gd").new()
var last_display := ""
var status := Label.new()
var activity := Label.new()
var notice_title := Label.new()
var map := preload("res://roam/minimap.gd").new()
var timeout := 0.0

func _ready() -> void:
	add_child(art)
	art.add_child(counters)
	for line in [wallet,status,activity,notice_title]:
		add_child(line)
		line.add_theme_constant_override("outline_size",5)
		line.add_theme_color_override("font_outline_color",Color("#211e1b"))
		line.add_theme_font_size_override("font_size",16)
	wallet.add_theme_font_override("font",Fonts.DISPLAY)
	wallet.add_theme_font_size_override("font_size",31)
	wallet.add_theme_constant_override("outline_size",0)
	notice_title.add_theme_font_override("font",Fonts.DISPLAY)
	notice_title.add_theme_font_size_override("font_size",31)
	status.add_theme_font_override("font",Fonts.BODY)
	activity.add_theme_font_override("font",Fonts.DISPLAY)
	wallet.position = art.bounds("MoneyText").position
	wallet.size = art.bounds("MoneyText").size
	wallet.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	wallet.add_theme_color_override("font_color",Color.WHITE)
	
	activity.position = Vector2(14,10)
	status.position = Vector2(202,117)
	status.size = Vector2(396,100)
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notice_title.position = Vector2(202,76)
	notice_title.size = Vector2(396,34)
	notice_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	notice_title.text = "STATUS"
	status.add_theme_color_override("font_color",Color("#31271e"))
	status.add_theme_constant_override("outline_size",0)
	stars.position=Vector2(706,74)
	add_child(stars)
	add_child(map)

func notice(text: String) -> void:
	status.text = text
	timeout = clampf(text.length() / 13.0,3.0,9.0)

func refresh(delta: float, car, arena, mission) -> void:
	art.visible = Online.hud_mode=="on"
	var event_active: bool = car.has_meta("minigame")
	wallet.visible = art.visible and not event_active
	map.visible = Online.hud_mode!="off"
	status.visible = map.visible
	activity.visible = map.visible
	timeout -= delta
	notice_title.visible = timeout > 0.0 and map.visible
	if timeout <= 0.0:
		status.text = ""
	wallet.text = MarkerInterface.currency(Campaign.state.money)
	var weapons: Array = arena.rigs.get(car,[])
	var display := "%d/%d/%d/%d" % [Campaign.state.tickets.size(),Campaign.state.wins.size(),int(timeout > 0),int(car.boost_seconds > 0)]
	counters.set_loadout(weapons)
	display += str(event_active)
	if display != last_display:
		last_display = display
		art.shapes.clear()
		art.put("InterfaceOverlay","InterfaceOverlayNitro" if car.boost_seconds > 0 else "InterfaceOverlayDeFreeze")
		if not event_active:
			art.put("InterfaceKeys")
			art.put("Tickets")
			art.put("TicketsCleared")
			art.put("TicketsCounterSlash")
			digits("TicketsCounterPosition",Campaign.state.wins.size(),"White")
			digits("TicketsTotalCounterPosition",Campaign.state.tickets.size(),"White")
		if timeout > 0:
			art.put("InterfaceStatusHeaderBackGround")
			art.put("InterfaceStatusBodyBackground","",Color(1,1,1,0.78))
		art.queue_redraw()
	activity.text = "" if mission.id == "" else "%s     %d / %d     %01d:%02d" % [Campaign.text_for(mission.id+"Title"),mission.score,mission.goal,int(mission.seconds)/60,int(mission.seconds)%60]


func digits(target: String, count: int, style: String, tint := Color.WHITE) -> void:
	var number := "%02d" % clampi(count,0,99)
	for i in 2:
		art.put(target+str(i+1),"InterfaceNumbers"+style+number[i],tint)
