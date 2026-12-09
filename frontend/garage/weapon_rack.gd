extends Control

signal cancelled
signal purchased(setup: Dictionary, cost: int)
const Layout := preload("res://race/mount_layout.gd")
const Bay := preload("res://frontend/garage/mount_bay.gd")
const Display := preload("res://frontend/fonts/Bebas.ttf")

class WeaponItem extends Button:
	var weapon := ""
	var rack
	func _get_drag_data(_pos: Vector2):
		if rack.picked!=weapon: rack.pick(weapon)
		var preview := Label.new()
		preview.text=text
		set_drag_preview(preview)
		return weapon

class SocketButton extends Control:
	var socket := ""
	var rack
	func _can_drop_data(_pos: Vector2, data: Variant) -> bool:
		return data is String and rack.can_place(data,socket)
	func _drop_data(_pos: Vector2, data: Variant) -> void:
		rack.fit(data,socket)
	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			if event.button_index==MOUSE_BUTTON_RIGHT:
				rack.remove_weapon(socket)
			elif event.button_index==MOUSE_BUTTON_LEFT:
				if rack.can_place(rack.picked,socket): rack.fit(rack.picked,socket)
				else: rack.inspect_socket(socket)
			accept_event()
	func _draw() -> void:
		var hot: bool = rack.can_place(rack.picked,socket)
		var ink := Color("#6eff86") if hot else Color("#c1cbd2")
		if rack.drawer.socket==socket and not hot: ink=Color("#ffcf72")
		var box := Rect2(Vector2(4,4),size-Vector2(8,8))
		for edge: Vector2 in [Vector2.ZERO,Vector2.RIGHT,Vector2.DOWN,Vector2.ONE]:
			var corner := box.position+box.size*edge
			var leg := (Vector2.ONE-edge*2.0)*5.5
			var bracket := PackedVector2Array([corner+Vector2(leg.x,0),corner,corner+Vector2(0,leg.y)])
			draw_polyline(bracket,Color(0,0,0,0.9),3.7,true)
			draw_polyline(bracket,ink,1.8,true)

var drawer:=preload("res://frontend/garage/perk_inventory.gd").new()
var before_perks: Array=[]
var fittings: Array=[]
var bay := Bay.new()
var bay_view := SubViewport.new()
var canvas := Control.new()
var setup: Dictionary
var before: Dictionary
var layout: Dictionary
var picked := ""
var markers := {}
var items := {}
var purchase := Button.new()
var status := Label.new()
var rotating := false

func open(id: String, saved: Dictionary) -> void:
	setup=saved.duplicate(true)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var backdrop := ColorRect.new()
	backdrop.color=Color("#151b21")
	backdrop.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var page:=VBoxContainer.new()
	add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page.offset_left=10
	page.offset_right=-10
	page.offset_top=6
	page.offset_bottom=-7
	var header := Label.new()
	header.add_theme_font_override("font",Display)
	header.add_theme_font_size_override("font_size",27)
	header.text="WEAPON SHOP"
	var heading:=HBoxContainer.new()
	page.add_child(heading)
	heading.add_child(header)
	var body:=HBoxContainer.new()
	body.size_flags_vertical=Control.SIZE_EXPAND_FILL
	page.add_child(body)
	var library:=VBoxContainer.new()
	library.custom_minimum_size.x=204
	body.add_child(library)
	var viewport_frame:=Control.new()
	viewport_frame.clip_contents=true
	viewport_frame.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	body.add_child(viewport_frame)
	var screen:=SubViewportContainer.new()
	screen.stretch=true
	screen.mouse_filter=Control.MOUSE_FILTER_IGNORE
	viewport_frame.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bay_view.own_world_3d=true
	bay_view.physics_object_picking=false
	screen.add_child(bay_view)
	bay_view.add_child(bay)
	bay.open(id,int(saved.get("skin",1)))
	before=Layout.current(saved,bay.sockets.keys())
	layout=before.duplicate()
	viewport_frame.add_child(canvas)
	canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	canvas.gui_input.connect(rotate_input)
	for socket: String in bay.sockets:
		var marker := SocketButton.new()
		marker.rack=self
		marker.socket=socket
		marker.size=Vector2(26,26)
		marker.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
		canvas.add_child(marker)
		markers[socket]=marker
	for group in ["primary","secondary","special"]:
		var title:=Label.new()
		title.text=group.to_upper()
		title.add_theme_font_override("font",Display)
		title.add_theme_font_size_override("font_size",18)
		library.add_child(title)
		var scroll := ScrollContainer.new()
		scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
		scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
		library.add_child(scroll)
		var list := VBoxContainer.new()
		list.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		scroll.add_child(list)
		var catalogue := Campaign.weapon_shop.keys()
		if Campaign.state.get("cheat_save",false):
			catalogue.append_array(["OrbitalStrikeCannon","Gunship","Bomber","AC130AutoGun1","AC130AutoGun2"])
		for wid: String in catalogue:
			var category: String="special" if Layout.special(wid) else Layout.channel(wid)
			if category!=group: continue
			var option := WeaponItem.new()
			option.rack=self
			option.weapon=wid
			option.toggle_mode=true
			option.text=str(Layout.WEAPONS.data[wid].name)
			if wid.begins_with("AC130"): option.text+=" "+wid.right(1)
			option.alignment=HORIZONTAL_ALIGNMENT_LEFT
			option.add_theme_font_size_override("font_size",13)
			option.tooltip_text=option.text+"   "+money(Layout.STOCK.data.get(wid,{}).get("price",0))
			option.pressed.connect(pick.bind(wid))
			list.add_child(option)
			items[wid]=option
	var drawer_space:=Control.new()
	drawer_space.custom_minimum_size.y=30
	page.add_child(drawer_space)
	var footer:=HBoxContainer.new()
	page.add_child(footer)
	var exit:=Button.new()
	exit.text="Exit"
	exit.pressed.connect(cancelled.emit)
	footer.add_child(exit)
	status.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	status.clip_text=true
	status.add_theme_font_size_override("font_size",12)
	footer.add_child(status)
	purchase.pressed.connect(buy)
	footer.add_child(purchase)
	before_perks=setup.get("weapon_perks",[]).duplicate(true)
	fittings=before_perks.duplicate(true)
	drawer.build(self,heading,viewport_frame)
	pick("")
	update_preview()

func money(n: int) -> String:
	return preload("res://frontend/marker_interface.gd").currency(n)

func can_place(id: String, socket: String) -> bool:
	return items.has(id) and Layout.allowed(id,socket,bay.sockets.keys())

func pick(id: String) -> void:
	picked=id if picked!=id else ""
	for key in items: items[key].set_pressed_no_signal(key==picked)
	for marker in markers.values(): marker.queue_redraw()

func fit(id: String, socket: String) -> void:
	if not can_place(id,socket): return
	Layout.place(layout,id,socket,bay.sockets.keys())
	inspect_socket(socket)
	update_preview()

func remove_weapon(socket: String) -> void:
	layout.erase(Layout.occupant(layout,socket))
	update_preview()

func inspect_socket(socket: String) -> void:
	pick("")
	drawer.inspect(Layout.occupant(layout,socket))

func update_preview(rebuild_model := true) -> void:
	if rebuild_model: bay.fit(layout)
	fittings=fittings.filter(func(row): return row is Dictionary and layout.get(row.get("socket",""))==row.get("weapon","") and preload("res://race/weapon_perks.gd").compatible(row.get("perk",""),row.get("weapon","")))
	drawer.rebuild()
	var cost := Layout.price_delta(before,layout)
	purchase.text="Purchase   "+money(cost)
	purchase.disabled=(before==layout and fittings==before_perks) or cost>Campaign.state.money
	status.text="Drag to fit  /  drag car to rotate  /  right-click to remove"
	if cost>Campaign.state.money: status.text="Insufficient cash  /  "+money(Campaign.state.money)+" available"
	for socket in markers:
		var equipped := str(layout.get(Layout.occupant(layout,socket),"Empty"))
		markers[socket].tooltip_text=socket+"  /  "+equipped
		markers[socket].queue_redraw()

func rotate_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT: rotating=event.pressed
	if event is InputEventMouseMotion and rotating and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		bay.rotate_car(event.relative.x)

func _process(_delta: float) -> void:
	if not bay.camera.is_inside_tree() or canvas.size.x<=1: return
	var projection := canvas.size/Vector2(bay_view.size).max(Vector2.ONE)
	for socket in markers:
		var marker: Control=markers[socket]
		var at: Vector3=bay.sockets[socket].global_position
		marker.position=bay.camera.unproject_position(at)*projection-marker.size*0.5

func buy() -> void:
	var cost:=Layout.price_delta(before,layout)
	if (before==layout and fittings==before_perks) or cost>Campaign.state.money: return
	setup.weapon_perks=fittings.duplicate(true)
	Layout.store(setup,layout)
	purchased.emit(setup,cost)
