extends PanelContainer

const Perks := preload("res://race/weapon_perks.gd")
const Layout := preload("res://race/mount_layout.gd")
const DISPLAY := preload("res://frontend/fonts/Bebas.ttf")
const FOOTER := 40.0
const TAB := 32.0
const HEIGHT := 155.0
var rack
var selected := ""
var socket := ""
var expanded := false
var pinned := false
var slide: Tween
var rarity := OptionButton.new()
var filter := OptionButton.new()
var shelf := HBoxContainer.new()
var empty := Label.new()
var detail := Label.new()
var title := Label.new()
var equip := Button.new()
var crate := Button.new()
var slots: Array[Button]=[]

func build(owner_rack, header: HBoxContainer, view: Control) -> void:
	rack=owner_rack
	var spacer:=Control.new()
	spacer.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	var caption:=Label.new()
	caption.text="CAR PERKS"
	caption.add_theme_font_override("font",DISPLAY)
	header.add_child(caption)
	for i in Perks.MAX_SLOTS:
		var button:=Button.new()
		button.custom_minimum_size=Vector2(35,35)
		button.add_theme_font_size_override("font_size",12)
		header.add_child(button)
		button.pressed.connect(remove_fitting.bind(i))
		slots.append(button)
	var info:=PanelContainer.new()
	view.add_child(info)
	info.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	info.offset_left=-225
	info.offset_right=-4
	info.offset_top=3
	info.mouse_filter=Control.MOUSE_FILTER_IGNORE
	var lines:=VBoxContainer.new()
	lines.mouse_filter=Control.MOUSE_FILTER_IGNORE
	info.add_child(lines)
	title.add_theme_font_override("font",DISPLAY)
	title.add_theme_font_size_override("font_size",17)
	lines.add_child(title)
	detail.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	detail.add_theme_font_size_override("font_size",12)
	lines.add_child(detail)
	for label in [title,detail]: label.mouse_filter=Control.MOUSE_FILTER_IGNORE
	rack.add_child(self)
	var background:=StyleBoxFlat.new()
	background.bg_color=Color("#16212bf9")
	background.border_width_top=1
	background.border_color=Color("#607585")
	background.content_margin_left=8
	background.content_margin_right=8
	add_theme_stylebox_override("panel",background)
	clip_contents=true
	set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	offset_left=10
	offset_right=-10
	offset_bottom=-FOOTER
	offset_top=-FOOTER-TAB
	# Clip the contents so their minimum size cannot force the closed drawer open.
	var clip:=Control.new()
	clip.mouse_filter=Control.MOUSE_FILTER_PASS
	add_child(clip)
	var rows:=VBoxContainer.new()
	clip.add_child(rows)
	rows.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	var handle:=Button.new()
	handle.text="PERK INVENTORY"
	handle.alignment=HORIZONTAL_ALIGNMENT_LEFT
	handle.add_theme_font_override("font",DISPLAY)
	handle.add_theme_font_size_override("font_size",17)
	handle.custom_minimum_size.y=26
	handle.pressed.connect(func(): pinned=not pinned; reveal(pinned or get_global_rect().has_point(get_global_mouse_position())))
	rows.add_child(handle)
	var filters:=HBoxContainer.new()
	rows.add_child(filters)
	rarity.add_item("All rarities")
	for tier: String in Perks.ODDS: rarity.add_item(tier)
	filter.add_item("All weapons")
	filter.add_item("Selected mount")
	for id: String in rack.items:
		filter.add_item(Layout.WEAPONS.data[id].name)
		filter.set_item_metadata(filter.item_count-1,id)
	rarity.item_selected.connect(func(_i): rebuild())
	filter.item_selected.connect(func(_i): rebuild())
	filters.add_child(rarity)
	filter.fit_to_longest_item=false
	filter.custom_minimum_size.x=125
	filters.add_child(filter)
	var gap:=Control.new()
	gap.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	filters.add_child(gap)
	crate.text="Roll crate   $5,000"
	crate.tooltip_text="Uses campaign cash. Common 44%, uncommon 28%, rare 15%, epic 8%, legendary 4%, mythic 1%. Rolls save immediately."
	crate.pressed.connect(roll_crate)
	filters.add_child(crate)
	equip.text="Equip on mount"
	equip.pressed.connect(add_fitting)
	filters.add_child(equip)
	var scroll:=ScrollContainer.new()
	scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.y=53
	rows.add_child(scroll)
	scroll.add_child(shelf)
	empty.add_theme_font_size_override("font_size",13)
	rows.add_child(empty)

func reveal(opened: bool) -> void:
	if expanded==opened: return
	expanded=opened
	if slide: slide.kill()
	slide=create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	slide.tween_property(self,"offset_top",-FOOTER-(HEIGHT if opened else TAB),0.17)

func _process(_delta: float) -> void:
	if rack: reveal(pinned or get_global_rect().has_point(get_global_mouse_position()) or filter.get_popup().visible or rarity.get_popup().visible)

func inspect(at_socket: String) -> void:
	socket=at_socket
	selected=""
	rebuild()

func weapon() -> String:
	return str(rack.layout.get(socket,""))

func show_perk(id: String) -> void:
	selected=id
	refresh_details()

func refresh_details() -> void:
	var id:=weapon()
	var gun: String=Layout.WEAPONS.data.get(id,{}).get("name","Empty")
	if socket.is_empty(): title.text="Select a mount"
	else: title.text=str(Layout.SOCKET_NAMES.get(socket,socket))+"  /  "+gun
	if selected!="":
		var rule: Dictionary=Perks.TABLE.data[selected]
		detail.text="%s  /  %s\n%s"%[rule.name,rule.rarity,rule.description]
	elif id!="":
		var fitted:=PackedStringArray()
		for row in rack.fittings:
			if row.socket==socket: fitted.append(Perks.TABLE.data[row.perk].name)
		var data: Dictionary=Layout.WEAPONS.data[id]
		var stats: String="V  /  Cooldown special" if Layout.special(id) else "%d rounds per magazine"%int(data.get("ammo",0))
		detail.text=stats+"\n"+("No perks fitted" if fitted.is_empty() else ", ".join(fitted))
	else: detail.text="Choose a weapon or inspect an installed mount."
	equip.disabled=not Perks.can_equip(Campaign.state.perk_inventory,rack.fittings,socket,id,selected)
	for i in slots.size():
		var button:=slots[i]
		button.disabled=i>=rack.fittings.size()
		button.text="-" if button.disabled else str(i+1)
		button.tooltip_text="Empty perk slot"
		button.modulate=Color.WHITE
		if not button.disabled:
			var row: Dictionary=rack.fittings[i]
			var rule: Dictionary=Perks.TABLE.data[row.perk]
			var words:=str(rule.name).split(" ")
			button.text=(words[0].left(1)+(words[1].left(1) if words.size()>1 else words[0].substr(1,1))).to_upper()
			button.modulate=Color(Perks.COLORS[rule.rarity])
			button.tooltip_text="%s (%s)  /  %s\nClick to remove."%[rule.name,rule.rarity,Layout.SOCKET_NAMES.get(row.socket,row.socket)]

func rebuild() -> void:
	for child in shelf.get_children():
		shelf.remove_child(child)
		child.queue_free()
	var stock: Dictionary=Campaign.state.perk_inventory
	var required:=weapon() if filter.selected==1 else str(filter.get_selected_metadata()) if filter.selected>1 else ""
	for key: String in Perks.TABLE.data:
		if int(stock.get(key,0))<=0: continue
		var rule: Dictionary=Perks.TABLE.data[key]
		if rarity.selected>0 and rarity.get_item_text(rarity.selected)!=rule.rarity: continue
		if filter.selected>0 and not Perks.compatible(key,required): continue
		var item:=Button.new()
		item.text="%s  x%d\n%s"%[rule.name,Perks.available(stock,rack.fittings,key),rule.rarity]
		item.modulate=Color(Perks.COLORS[rule.rarity])
		item.add_theme_font_size_override("font_size",13)
		item.tooltip_text=rule.description
		item.pressed.connect(show_perk.bind(key))
		shelf.add_child(item)
	empty.text="No perks match these filters." if not stock.is_empty() else "Open a crate to collect your first perk."
	empty.visible=shelf.get_child_count()==0
	crate.disabled=Campaign.state.money<Perks.CRATE_PRICE
	refresh_details()

func roll_crate() -> void:
	var id:=Perks.buy_crate()
	if id=="":
		rack.status.text=Campaign.save_error if not Campaign.save_error.is_empty() else "Insufficient cash"
		return
	selected=id
	rarity.select(0)
	filter.select(0)
	rack.update_preview(false)
	rack.status.text="Crate opened  /  %s  /  %s remaining"%[Perks.TABLE.data[id].name,rack.money(Campaign.state.money)]

func add_fitting() -> void:
	if not Perks.can_equip(Campaign.state.perk_inventory,rack.fittings,socket,weapon(),selected): return
	rack.fittings.append({"socket":socket,"weapon":weapon(),"perk":selected})
	rack.update_preview(false)

func remove_fitting(i: int) -> void:
	if i>=rack.fittings.size(): return
	var old: Dictionary=rack.fittings.pop_at(i)
	socket=old.socket
	selected=old.perk
	rack.update_preview(false)
