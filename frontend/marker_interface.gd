extends Control

const Graphics := preload("res://frontend/cast_graphics.gd")
const INK := Color("#151313")
const RED := Color("#a8211d")
const PAPER := Color("#e3d9be")
const DIM := Color(0.66,0.66,0.66)
var art := Graphics.new()
const Fonts := preload("res://frontend/fonts/fonts.gd")

static func currency(amount: int) -> String:
	var digits := str(absi(amount))
	var cursor := digits.length() - 3
	while cursor > 0:
		digits = digits.insert(cursor,",")
		cursor -= 3
	return "$" + digits

static func font(style: String) -> Font:
	match style:
		"display": return Fonts.DISPLAY
		"shop": return Fonts.SHOP
		"records": return Fonts.RECORDS
		_: return Fonts.BODY

func header(kind: String) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(art)
	art.put("InterfaceOverlay","InterfaceOverlayDeFreeze")
	art.put("Stripes")
	art.put(kind+"Header")
	art.put("Tickets")
	art.put("TicketsCleared")
	art.put("TicketsCounterSlash")
	for counter in [["TicketsCounterPosition",Campaign.state.wins.size()],["TicketsTotalCounterPosition",Campaign.state.tickets.size()]]:
		var value := "%02d" % clampi(int(counter[1]),0,99)
		for i in 2:
			art.put(str(counter[0])+str(i+1),"InterfaceNumbersWhite"+value[i])
	write(currency(Campaign.state.money),art.bounds("MoneyText"),24,Color.WHITE,"display",HORIZONTAL_ALIGNMENT_RIGHT)

func write(value: String, area: Rect2, pixels: int, tint := Color.WHITE, style := "display",
		align := HORIZONTAL_ALIGNMENT_LEFT, wrap := false) -> Label:
	if style == "display":
		pixels = roundi(pixels * 1.30)
	var line := Label.new()
	line.text = value
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.horizontal_alignment = align
	line.vertical_alignment = VERTICAL_ALIGNMENT_TOP if wrap else VERTICAL_ALIGNMENT_CENTER
	if wrap:
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.add_theme_font_override("font",font(style))
	line.add_theme_font_size_override("font_size",pixels)
	line.add_theme_color_override("font_color",tint)
	line.add_theme_constant_override("line_spacing",0)
	if not wrap:
		var natural := font(style).get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels).x
		if natural > area.size.x and natural > 0:
			line.scale.x = area.size.x / natural
	line.position = area.position
	line.size = Vector2(area.size.x / line.scale.x,area.size.y)
	add_child(line)
	return line

func hotspot(key: String, resource: String, accessible_name: String, callback: Callable,
		enabled := true, normal := Color.WHITE) -> Button:
	art.put(key,resource,normal)
	var shape: Dictionary = art.shapes.back()
	var b := Button.new()
	b.name = accessible_name.validate_node_name()
	b.disabled = not enabled
	b.flat = true
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if enabled else Control.CURSOR_ARROW
	for state in ["normal","hover","focus","pressed","disabled","hover_pressed"]:
		b.add_theme_stylebox_override(state,StyleBoxEmpty.new())
	for state in ["font_color","font_hover_color","font_focus_color","font_pressed_color","font_disabled_color"]:
		b.add_theme_color_override(state,Color.TRANSPARENT)
	var bounds := art.bounds(key,resource)
	b.clip_text = true
	b.custom_minimum_size = Vector2.ZERO
	b.add_theme_font_size_override("font_size",1)
	b.pressed.connect(func(): GameAudio.sfx("Select_SFX"); callback.call())
	if enabled:
		var hover := func():
			shape.color = Color.WHITE
			art.queue_redraw()
			GameAudio.sfx("Rollover_SFX",-20)
		var leave := func():
			shape.color = normal
			art.queue_redraw()
		b.mouse_entered.connect(hover)
		b.mouse_exited.connect(leave)
		b.focus_entered.connect(hover)
		b.focus_exited.connect(leave)
	add_child(b)
	# Set the final hit area after theme resolution. An invisible caption can
	# otherwise grow the minus button across its neighboring plus button.
	b.position = bounds.position
	b.size = bounds.size
	return b

func footer(right: String, left_action: Callable, right_action: Callable, enabled := true, title := "") -> void:
	hotspot("LeftButton","ExitButton","Exit",left_action,true,DIM)
	hotspot("RightButton",right+"Button",right if title == "" else title,right_action,enabled,DIM)

func caption_on_hover(b: Button, label: Label) -> void:
	label.hide()
	b.mouse_entered.connect(label.show)
	b.mouse_exited.connect(label.hide)
	b.focus_entered.connect(label.show)
	b.focus_exited.connect(label.hide)

