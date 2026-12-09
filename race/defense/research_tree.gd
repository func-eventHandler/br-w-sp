extends Control
## Canvas coordinates are grid cells. Edges and purchases are derived from the same
## prerequisites the authority validates, including branches already researched.
signal ordered(action: String, price: int)
signal inspected(detail: String)
const Ops := preload("res://race/defense/operations.gd")
const Card := preload("res://race/defense/research_card.gd")
const CELL := Vector2(182,67)
const CARD := Vector2(157,55)
const PAD := Vector2(10,12)
const DESCRIPTIONS := {"Rusty minigun":"Extended spin-up. Each round deals 2.5 damage.","Gatling gun":"Three barrels spin up for a full second before firing 6-damage rounds.","Marksman":"Hold the right mouse button to look through the precision sight.","The Executioner":"Heavy single-shot rifle with a small magazine and precision sight.","Dualbarrel":"Two heavy blasts with recoil, followed by a two-second reload.","Zapper":"A short electric arc seeks an enemy ahead of the muzzle.","Beam gun":"Automatic green energy bolts.","Sentry servos":"Ground sentries take 30% less time between shots.","Sentry overdrive":"Ground sentries deal 65% more damage.","SAM guidance":"Increase the SAM acquisition radius by 26%.","Heavy interceptors":"SAM hits deal 65% more damage.","Field logistics":"Reduce team resupply from 95 to 55 salvage."}
var cards: Dictionary={}
var offers: Dictionary
var bank:=0
var page: String

func build(tab: String,driver: Dictionary,state: Dictionary,available: Dictionary) -> void:
	page=tab
	offers=available
	bank=state.bank
	for child in get_children():
		remove_child(child)
		child.queue_free()
	cards.clear()
	custom_minimum_size=Vector2.ZERO
	match tab:
		"Weapons": weapons(driver)
		"Garage": fleet(driver)
		"Tuning": tuning(driver)
		"Base": reactor(state)
		"Support": support(state)
	queue_redraw()

func weapons(d: Dictionary) -> void:
	var owned:=Ops.researched(d)
	for id:String in Ops.TREE:
		var row:Dictionary=Ops.TREE[id]
		var detail:=str(DESCRIPTIONS.get(id,"%s research. Costs %d salvage."%[row.branch,int(row.cost)]))
		card(id,row.parent,row.tier,row.lane,id,id,"Equipped" if d.primary==id else ("Owned" if owned.has(id) else ""),detail,row.model)

func chassis_name(id:String) -> String:
	return Ops.VEHICLES[id].name

func fleet(d: Dictionary) -> void:
	for id:String in Ops.VEHICLES:
		var row:Dictionary=Ops.VEHICLES[id]
		var detail:="%s · Tier %d. This chassis keeps its own tuning."%[row.branch,row.tier]
		if Ops.SPECIALS.has(id): detail+="  Special: "+str(Ops.SPECIALS[id]).trim_prefix("BR5_")+"."
		card(id,row.parent,row.tier,row.lane,row.name,"Drive "+id,"Driving" if id==d.car else ("Owned" if d.cars.has(id) else ""),detail,id)

func tuning(d: Dictionary) -> void:
	var levels:Array=d.cars[d.car]
	card("car","",0,2,chassis_name(d.car),"","Driving","Upgrades apply to the currently selected chassis.",d.car)
	for i in Ops.STATS.size():
		var stat:String=Ops.STAT_NAMES[i]
		for tier in range(1,11):
			var id:=stat+" "+str(tier)
			var parent:="car" if tier==1 else stat+" "+str(tier-1)
			card(id,parent,tier,i,id,stat if tier==levels[i]+1 else "","Installed" if tier<=levels[i] else "","%s • tier %d of 10"%( [stat,tier] ))

func reactor(s: Dictionary) -> void:
	card("core","",0,1,"Reactor","","Online","Current structure %d / %d HP."%[ceili(s.hp),int(s.max_hp)])
	card("plate","core",1,0,"Armor  ·  Mk %d"%(s.armor+1),"Reinforce core (+300 HP)","","Add 300 maximum and current core HP.")
	card("repair","core",1,1,"Damage control","Repair core (+400)","Full health" if s.hp>=s.max_hp else "","Restore up to 400 core HP.")
	for tier in range(1,6):
		var id:="Core turret Mk %d"%tier
		card(id,"core" if tier==1 else "Core turret Mk %d"%(tier-1),tier,2,id,id,"Installed" if s.gun>=tier else "","Mk %d increases the permanent turret’s damage and rate of fire."%tier)
	card("mag","Core turret Mk 1",2,3,"Magazine  ·  Mk %d"%(s.mag+1),"Expand core magazine","","Add 90 shells to total capacity and current supply.")
	card("restock","Core turret Mk 1",2,4,"Restock shells","Restock core shells","Full" if s.gun and s.ammo>=Ops.magazine(s) else "","Refill the reactor turret magazine.")

func support(s: Dictionary) -> void:
	var tech:Dictionary=s.get("research",{})
	card("depot","",0,1,"Field depot","","Online","Team salvage funds research and field supplies.")
	card("gun","depot",1,0,"Ground sentry","Build ground sentry","","Build a ground-only turret for the next wave. Construction opens sentry research.")
	card("sam","depot",1,1,"SAM battery","Build air-only SAM","","Build an anti-air turret for the next wave. Construction opens SAM research.")
	card("resupply","depot",1,2,"Resupply team","Resupply team","","Refill ammunition for every driver.")
	var positions:={"Sentry servos":[2,0],"Sentry overdrive":[3,0],"SAM guidance":[2,1],"Heavy interceptors":[3,1],"Field logistics":[1,3]}
	for id:String in Ops.FIELD_RESEARCH:
		var pos:Array=positions[id]
		var parent:String=Ops.FIELD_RESEARCH[id][0]
		card(id,parent if parent!="" else "depot",pos[0],pos[1],id,id,"Installed" if tech.has(id) else "",DESCRIPTIONS[id])

func card(id:String,parent:String,col:int,row:int,title:String,action:String,status:String,detail:String,art:="") -> void:
	var at:=PAD+Vector2(col,row)*CELL
	var offered:=offers.has(action) and action!=""
	var price:=int(offers[action][1]) if offered else locked_price(id,action)
	var owned:=not status.is_empty()
	var can_buy:=offered and price<=bank
	var button:=Card.new()
	button.position=at
	button.custom_minimum_size=CARD
	button.size=CARD
	button.caption=title
	button.family={"Weapons":"WEAPON","Garage":"BODY","Tuning":"TUNING","Base":"REACTOR","Support":"SUPPORT"}[page]
	button.available=offered
	button.installed=owned
	button.affordable=can_buy
	button.illustration=art if art!="" else illustration(id)
	if owned:
		button.cost_label="EQUIP" if offered and price==0 else status.to_upper()
	elif price>=0:
		button.cost_label="S %d"%price
	else:
		button.cost_label="LOCKED"
	var hint:=detail
	if not offered and not owned and cards.has(parent): hint+="  Requires "+str(cards[parent].title)+"."
	if offered: hint+=("  Equip for free." if price==0 else "  Cost: %d salvage."%price)
	button.tooltip_text=hint
	button.accessibility_name=title+"  "+button.cost_label
	button.focus_mode=Control.FOCUS_ALL
	button.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND if can_buy else Control.CURSOR_ARROW
	button.mouse_entered.connect(func(): inspected.emit(hint))
	button.focus_entered.connect(func(): inspected.emit(hint))
	if can_buy: button.pressed.connect(func():
		if not get_parent().suppress_click: ordered.emit(action,price))
	else: button.pressed.connect(func():
		if get_parent().suppress_click: return
		if offered and not can_buy:
			button.deny()
			inspected.emit("Need %d more salvage for %s."%[price-bank,title])
		else: inspected.emit(hint))
	add_child(button)
	cards[id]={"at":at,"parent":parent,"title":title,"available":offered or owned,"art":button.illustration}
	custom_minimum_size=custom_minimum_size.max(at+CARD+PAD)

func locked_price(id:String,action:String) -> int:
	if page=="Weapons": return int(Ops.TREE[id].cost)
	if page=="Garage": return int(Ops.VEHICLES[id].cost)
	if page=="Tuning" and id!="car": return 80+(int(id.get_slice(" ",id.get_slice_count(" ")-1))-1)*85
	if Ops.FIELD_RESEARCH.has(id):return Ops.FIELD_RESEARCH[id][1]
	if id.begins_with("Core turret Mk "):return 2400+(int(id.right(1))-1)*1800
	if action=="Build ground sentry": return 240
	if action=="Build air-only SAM": return 320
	return -1

func illustration(id:String) -> String:
	if page=="Tuning":
		if id.begins_with("Primary"): return "BR5_MachineGun"
		if id.begins_with("Secondary"): return "RocketPod"
		return str(cards.get("car",{}).get("art","repair"))
	if id=="repair" or id=="plate": return "repair"
	if id=="gun" or id.begins_with("Core turret") or id.begins_with("Sentry"): return "gun"
	if id=="sam" or id in ["SAM guidance","Heavy interceptors"]: return "sam"
	if id=="core" or id=="depot": return "core"
	return "ammo"

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,size),Color("#020205"))
	for x in range(0,ceili(size.x),20):
		draw_line(Vector2(x,0),Vector2(x,size.y),Color("#101019") if x%80==0 else Color("#090910"))
	for y in range(0,ceili(size.y),20):
		draw_line(Vector2(0,y),Vector2(size.x,y),Color("#101019") if y%80==0 else Color("#090910"))
	for node in cards.values():
		if not cards.has(node.parent): continue
		var a:Vector2=cards[node.parent].at+Vector2(CARD.x,CARD.y*.5)
		var b:Vector2=node.at+Vector2(0,CARD.y*.5)
		var mid:=roundf((b.x+a.x)*.5)
		var ink:=Color("#b7b7bd") if node.available else Color("#676872")
		draw_line(a,Vector2(mid,a.y),ink,1.3,true)
		if a.y!=b.y:draw_line(Vector2(mid,a.y),Vector2(mid,b.y),ink,1.3,true)
		draw_line(Vector2(mid,b.y),b-Vector2(3,0),ink,1.3,true)
		draw_colored_polygon(PackedVector2Array([b,b+Vector2(-5,-3),b+Vector2(-5,3)]),ink)
