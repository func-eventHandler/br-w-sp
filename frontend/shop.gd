extends Control

signal closed
signal custom_race_requested(document: Dictionary)
signal race_requested(id: String)
signal equipment_changed
const Interface := preload("res://frontend/marker_interface.gd")
const TINT := {"SafeHouse":Color("#62a6e0"),"WeaponShop":Color("#aa253b"),"TuneShop":Color("#456d35"),"SprayShop":Color("#e232a9")}
var kind := ""
var vehicle_id := ""
var draft: Dictionary
var selected_ticket := ""
var graphics
var contents
var preview
var mission_id := ""

func open(shop: String, id: String, hub, event_id := "") -> void:
	kind = shop
	vehicle_id = id
	mission_id = event_id
	draft = Campaign.setup_for(id).duplicate(true)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if kind=="WeaponShop" and Campaign.cheat("mount_shop",true):
		var rack := preload("res://frontend/garage/weapon_rack.gd").new()
		add_child(rack)
		rack.open(id,draft)
		rack.cancelled.connect(closed.emit)
		rack.purchased.connect(func(kit,cost):
			Campaign.state.money-=cost
			Campaign.state.garage[vehicle_id]=kit
			Campaign.save()
			equipment_changed.emit()
			closed.emit())
		return
	preview = preload("res://frontend/vehicle_preview.gd").new()
	add_child(preview)
	preview.begin(hub,kind,hub.locations.locked_marker)
	if kind=="SafeHouse":
		contents=preload("res://frontend/garage/safehouse.gd").new()
		add_child(contents)
		contents.open(vehicle_id)
		contents.selected.connect(func(id):
			vehicle_id=id
			preview.select(id))
		contents.photo_changed.connect(preview.set_photo)
		contents.photo_turn.connect(func(value): preview.photo_direction=value)
		contents.drive.connect(drive)
		contents.exit_requested.connect(closed.emit)
		return
	refresh()

func refresh() -> void:
	if is_instance_valid(contents):
		remove_child(contents)
		contents.queue_free()
	if kind == "TicketMaster":
		contents = preload("res://frontend/ticket_board.gd").new()
		contents.chosen_id = selected_ticket
		contents.custom_requested.connect(custom_race_requested.emit)
		contents.chosen.connect(choose_ticket)
		contents.departed.connect(func(id): race_requested.emit(id))
		contents.back.connect(func(): closed.emit())
		add_child(contents)
		return
	contents = Interface.new()
	add_child(contents)
	contents.header(kind)
	graphics = contents.art
	match kind:
		"SafeHouse":
			garage()
			contents.footer("Select",func(): closed.emit(),drive)
		"SpecialMission","DailyChallenge":
			preload("res://frontend/mission_card.gd").draw_on(contents,kind,mission_id)
			contents.footer("Accept",func(): closed.emit(),func(): race_requested.emit(mission_id))
		_:
			match kind:
				"WeaponShop": weapons()
				"TuneShop": stats(true)
				"SprayShop": paint()
			var cost := total()
			graphics.put("TotalCost","",TINT[kind])
			graphics.put("TotalCostBackGround")
			field("TotalCostHeaderText",Campaign.text_for("TotalCostHeaderText"),28,Interface.PAPER,"shop",HORIZONTAL_ALIGNMENT_RIGHT)
			var display := Campaign.text_for("NoCharge") if Campaign.shop_is_free(kind) else Interface.currency(cost)
			field("TotalCostText",display,40,Interface.RED if cost > Campaign.state.money else Interface.INK,"display",HORIZONTAL_ALIGNMENT_RIGHT)
			contents.footer("Buy",func(): closed.emit(),buy,draft != Campaign.setup_for(vehicle_id) and cost <= Campaign.state.money)

func field(key: String, caption: String, pixels: int, tint: Color, style := "display", align := HORIZONTAL_ALIGNMENT_LEFT, wrap := false) -> Label:
	return contents.write(caption,graphics.bounds(key),pixels,tint,style,align,wrap)

func choose_ticket(id: String) -> void:
	selected_ticket = id
	refresh()

func garage() -> void:
	stats(false)
	graphics.put("SafeHouseCarName","",TINT[kind])
	field("SafeHouseCarNameText",Campaign.models[vehicle_id].name,30,Interface.PAPER,"shop",HORIZONTAL_ALIGNMENT_CENTER)
	for step in [-1,1]:
		var key := "Previous" if step == -1 else "Next"
		contents.hotspot("SafeHouseCarSelect%sArrowButton" % key,"",key+" car",cycle.bind(step),true,Interface.DIM)

func cycle(step: int) -> void:
	var cars: Array = Campaign.garage_cars()
	vehicle_id = cars[posmod(cars.find(vehicle_id) + step,cars.size())]
	draft = Campaign.setup_for(vehicle_id).duplicate(true)
	preview.select(vehicle_id)
	refresh()

func drive() -> void:
	Campaign.state.car = vehicle_id
	Campaign.state.body = "Car"
	Campaign.save()
	equipment_changed.emit()
	closed.emit()

func weapons() -> void:
	for slot in ["Primary","Secondary"]:
		graphics.put("WeaponShop"+slot+"WeaponDots")
		graphics.put("WeaponShop"+slot+"Weapons","",TINT[kind])
		field("WeaponShop"+slot+"WeaponsText",slot.to_upper(),14,Interface.PAPER,"shop",HORIZONTAL_ALIGNMENT_CENTER)
	for id in Campaign.weapon_shop:
		if str(id).begins_with("BR5_"): continue
		var item: Dictionary = Campaign.weapon_shop[id]
		var key := "WeaponShop"+str(id)
		var b: Button = contents.hotspot(key+"Button","",item.title,change.bind(item.slot,id),true,Interface.DIM)
		if draft.get(item.slot) == id:
			graphics.put(key+"Equipped")
		hover_price(b,key+"NameText",str(item.title).to_upper())
		hover_price(b,key+"PriceText",Interface.currency(item.price))

func hover_price(b: Button, key: String, text: String) -> void:
	var label := field(key,text,16,Color.WHITE)
	label.add_theme_constant_override("outline_size",2)
	label.add_theme_color_override("font_outline_color",Color("#362f2e"))
	contents.caption_on_hover(b,label)

func stats(editable: bool) -> void:
	graphics.put(kind+"CarStats","",TINT[kind])
	graphics.put(kind+"BackGroundStats")
	field(kind+"CarStatsText",Campaign.models[vehicle_id].name if editable else "STATISTICS",24 if editable else 28,Interface.PAPER,"shop")
	var caps: Dictionary = Campaign.variants[vehicle_id.to_lower()].upgrades
	for key in Campaign.UPGRADE_PRICES:
		var ammo: bool = key in ["primary","secondary"]
		var name_part := str(key).capitalize()+("Weapon" if ammo else "")
		var stem := kind+name_part+"Upgrade"
		for i in int(caps[key][1]):
			var full: bool = i < int(draft.upgrades[key])
			var resource := ("WeaponUpgradeSlot" if ammo else "CarUpgradeSlot") + ("Full" if full else "Open")
			graphics.put(stem+str(i+1),resource)
		if editable:
			contents.hotspot(stem+"PlusButton","","Add "+str(key),upgrade.bind(key),int(draft.upgrades[key]) < int(caps[key][1]),Interface.DIM)
			contents.hotspot(stem+"MinusButton","","Remove "+str(key),downgrade.bind(key),draft.upgrades[key] > Campaign.setup_for(vehicle_id).upgrades[key],Interface.DIM)

func paint() -> void:
	var gloss:=HSlider.new()
	gloss.position=Vector2(120,366)
	gloss.size=Vector2(160,20)
	gloss.min_value=0
	gloss.max_value=2
	gloss.step=0.05
	gloss.value=draft.get("reflectance",1.0)
	gloss.tooltip_text="Paint reflection intensity"
	gloss.accessibility_name="Paint gloss"
	contents.add_child(gloss)
	var caption:Label=contents.write("Gloss  %d%%"%roundi(gloss.value*100),Rect2(120,339,160,26),16,Color.WHITE)
	gloss.value_changed.connect(func(value):
		draft.reflectance=value
		caption.text="Gloss  %d%%"%roundi(value*100)
		if preview.parked.has(vehicle_id): preview.parked[vehicle_id].get_node("Visual").set_reflectance(value)
		var buy_button=contents.get_node_or_null("Buy") as Button
		if buy_button: buy_button.disabled=draft==Campaign.setup_for(vehicle_id) or total()>Campaign.state.money)
	for i in 4:
		var key := "SprayShopSkinPosition%d" % (i+1)
		var resource := "Skin%d%s" % [i+1,vehicle_id]
		var tint := Color.WHITE if int(draft.skin) == i+1 else Interface.DIM
		var model: Dictionary=Campaign.models[vehicle_id]
		var bonus: bool = model.get("br3",false) or model.get("br5",false)
		if bonus and not model.textures.has("skin%d"%(i+1)): continue
		if bonus: resource = key
		var b: Button = contents.hotspot(key,resource,"Skin %d" % (i+1),change.bind("skin",i+1),true,tint)
		if bonus:
			var swatch := TextureRect.new()
			swatch.texture = load("res://vehicles/textures/"+str(Campaign.models[vehicle_id].textures["skin%d"%(i+1)]))
			swatch.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			swatch.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
			swatch.modulate = tint
			b.add_child(swatch)
			swatch.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		graphics.put(key+"Mask","",tint)
		hover_price(b,key+"PriceText",Interface.currency(Campaign.PAINT_PRICES[i]))

func upgrade(key: String) -> void:
	var cap: int = Campaign.variants[vehicle_id.to_lower()].upgrades[key][1]
	draft.upgrades[key] = mini(int(draft.upgrades[key])+1,cap)
	refresh()

func downgrade(key: String) -> void:
	draft.upgrades[key] = maxi(int(draft.upgrades[key])-1,Campaign.setup_for(vehicle_id).upgrades[key])
	refresh()

func change(key: String, value: Variant) -> void:
	draft[key] = value
	if kind=="WeaponShop": draft.erase("mount_layout")
	preview.display(vehicle_id,draft)
	refresh()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		closed.emit()

func total() -> int:
	if Campaign.shop_is_free(kind):
		return 0
	var previous := Campaign.setup_for(vehicle_id)
	var cost := 0
	for slot in ["primary","secondary"]:
		if previous.get(slot) != draft.get(slot):
			cost += int(Campaign.weapon_shop[draft[slot]].price)
	if int(previous.skin) != int(draft.skin):
		cost += Campaign.PAINT_PRICES[int(draft.skin)-1]
	for key in draft.upgrades:
		cost += int(draft.upgrades[key] - previous.upgrades[key]) * int(Campaign.UPGRADE_PRICES.get(key,0))
	return cost

func buy() -> void:
	var price := total()
	if draft == Campaign.setup_for(vehicle_id) or price > Campaign.state.money:
		return
	Campaign.state.money -= price
	Campaign.state.garage[vehicle_id] = draft.duplicate(true)
	Campaign.save()
	equipment_changed.emit()
	closed.emit()


