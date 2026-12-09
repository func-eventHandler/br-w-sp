extends Control

const Ops := preload("res://race/defense/operations.gd")
const Fonts := preload("res://frontend/fonts/fonts.gd")
var mission
var board:=Label.new()
var prompt:=Label.new()
var backdrop:=ColorRect.new()
var depot:=PanelContainer.new()
var tabs:=TabContainer.new()
var balance:=Label.new()
var details:=Label.new()
var shopping:=false
var last_menu: Array=[]

func bind(director) -> void:
	mission=director
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter=MOUSE_FILTER_IGNORE
	var sight:=preload("res://race/defense/sight.gd").new()
	sight.car=director.game.player
	add_child(sight)
	for label in [board,prompt]:
		add_child(label)
		label.mouse_filter=MOUSE_FILTER_IGNORE
		label.add_theme_font_override("font",Fonts.DISPLAY)
		label.add_theme_font_size_override("font_size",19)
		label.add_theme_constant_override("outline_size",5)
	board.set_anchors_and_offsets_preset(PRESET_TOP_RIGHT)
	board.offset_left=-290
	board.offset_right=-12
	board.offset_top=8
	board.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	prompt.set_anchors_and_offsets_preset(PRESET_CENTER_TOP)
	prompt.offset_top=53
	prompt.offset_left=-235
	prompt.offset_right=235
	prompt.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	backdrop.color=Color(0.01,0.015,0.025,0.85)
	backdrop.hide()
	add_child(depot)
	depot.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	depot.offset_left=24
	depot.offset_right=-24
	depot.offset_top=23
	depot.offset_bottom=-23
	var frame:=StyleBoxFlat.new()
	frame.bg_color=Color("#17191c")
	frame.border_color=Color("#62666b")
	frame.set_border_width_all(1)
	for side in [SIDE_LEFT,SIDE_RIGHT,SIDE_TOP,SIDE_BOTTOM]: frame.set_content_margin(side,10)
	depot.add_theme_stylebox_override("panel",frame)
	var col:=VBoxContainer.new()
	depot.add_child(col)
	var title:=HBoxContainer.new()
	col.add_child(title)
	title.add_child(balance)
	balance.add_theme_font_override("font",Fonts.DISPLAY)
	balance.add_theme_font_size_override("font_size",24)
	balance.size_flags_horizontal=SIZE_EXPAND_FILL
	var close:=Button.new()
	close.text="Back to car"
	title.add_child(close)
	close.pressed.connect(set_shop.bind(false))
	col.add_child(tabs)
	var panel:=StyleBoxFlat.new()
	panel.bg_color=Color("#020205")
	panel.border_color=Color("#36383f")
	panel.set_border_width_all(1)
	tabs.add_theme_stylebox_override("panel",panel)
	for style in ["tab_selected","tab_unselected","tab_hovered"]:
		var tab_style:=StyleBoxFlat.new()
		tab_style.bg_color=Color("#182a40") if style=="tab_selected" else Color("#101114")
		tab_style.border_color=Color("#768b9f") if style=="tab_selected" else Color("#42454a")
		tab_style.set_border_width_all(1)
		tab_style.set_content_margin(SIDE_LEFT,10)
		tab_style.set_content_margin(SIDE_RIGHT,10)
		tab_style.set_content_margin(SIDE_TOP,4)
		tab_style.set_content_margin(SIDE_BOTTOM,4)
		tabs.add_theme_stylebox_override(style,tab_style)
	tabs.add_theme_font_size_override("font_size",14)
	tabs.size_flags_vertical=SIZE_EXPAND_FILL
	for title_text in ["Weapons","Garage","Tuning","Base","Support"]:
		var scroll:=preload("res://race/defense/research_scroll.gd").new()
		scroll.name=title_text
		scroll.follow_focus=true
		tabs.add_child(scroll)
		var tree:=preload("res://race/defense/research_tree.gd").new()
		tree.size_flags_horizontal=SIZE_EXPAND_FILL
		tree.size_flags_vertical=SIZE_EXPAND_FILL
		scroll.add_child(tree)
		tree.ordered.connect(mission.purchase)
		tree.inspected.connect(func(line): details.text=line)
	tabs.tab_changed.connect(func(_index): if shopping: refresh())
	col.add_child(details)
	details.custom_minimum_size.y=30
	details.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	details.add_theme_font_size_override("font_size",13)
	details.add_theme_color_override("font_color",Color("#b7c8ce"))
	depot.hide()

func refresh() -> void:
	var s: Dictionary=mission.state
	var game=mission.game
	visible=game.stage=="racing" and not game.paused
	var rest: bool=s.phase=="break"
	var near: bool=game.player.global_position.distance_to(Ops.SHOP)<Ops.SHOP_RADIUS
	if shopping and (not rest or not visible or not near or game.player.health<=0): set_shop(false)
	board.text="WAVE %03d   /   %s\n%s   ·   %d SALVAGE"%[maxi(1,s.wave),str(s.title).to_upper(),("RESUPPLY  %02d:%02d"%[ceili(s.timer)/60,ceili(s.timer)%60]) if rest else ("%d HOSTILES"%mission.remaining()),s.bank]
	if s.phase=="meltdown": board.text="REACTOR LOST   /   WAVE %03d"%s.wave
	prompt.text=("[E]  SUPPLY DEPOT" if near else "Depot to upgrade  ·  All drivers in green ring to skip") if rest and not shopping else ""
	if not shopping: return
	var driver: Dictionary=s.drivers.get(mission.local_id(),{})
	if driver.is_empty(): return
	balance.text="RESEARCH   /   %d SALVAGE"%s.bank
	var choices:=Ops.options(driver,s)
	var tab:=tabs.get_current_tab_control()
	var view:=[tab.name,choices,s.bank,driver.revision,s.hp,s.gun,s.mag]
	if view==last_menu: return
	last_menu=view.duplicate(true)
	tab.get_child(0).build(str(tab.name),driver,s,choices)
	details.text="Select an available upgrade to spend team salvage."

func set_shop(on: bool) -> void:
	shopping=on
	depot.visible=on
	backdrop.visible=on
	board.visible=not on
	prompt.visible=not on
	for pad in mission.base.pads.values():
		for sign_label in pad.get_children():
			if sign_label is Label3D: sign_label.visible=not on
	mission.game.player.set_meta("input_suspended",on)
	if on:
		mission.game.player.release_mouse()
		last_menu=[]
		refresh()

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or Online.typing or not is_instance_valid(mission): return
	if shopping and event.is_action_pressed("pause"):
		set_shop(false)
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.keycode==KEY_E and event.pressed and not event.echo and mission.state.phase=="break" and mission.game.player.health>0 and mission.game.player.global_position.distance_to(Ops.SHOP)<Ops.SHOP_RADIUS:
		set_shop(not shopping)
		get_viewport().set_input_as_handled()
