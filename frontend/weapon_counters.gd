extends "res://frontend/cast_graphics.gd"

const PLATES := ["InterfacePrimaryWeapon","InterfaceSecondaryWeapon"]
const FONT := preload("res://frontend/fonts/Bebas.ttf")
var lanes: Array[Control]=[]
var labels: Array[Label]=[]
var elapsed := [0.0,0.0]
var rounds := [-1,-1]
var reserves := [-1,-1]
var low := [false,false]
var readiness:=Label.new()
var specials: Array=[]
var installed: Array
var grouped := [[],[]]

func _ready() -> void:
	for key in PLATES:
		var box:=bounds(key+"Type")
		var lane:=Control.new()
		lane.mouse_filter=Control.MOUSE_FILTER_IGNORE
		lane.clip_contents=true
		lane.position=box.position
		lane.size=box.size
		add_child(lane)
		lanes.append(lane)
		var label:=Label.new()
		label.mouse_filter=Control.MOUSE_FILTER_IGNORE
		label.add_theme_font_override("font",FONT)
		label.add_theme_font_size_override("font_size",13)
		label.modulate=Color("#ece9e6")
		label.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
		lane.add_child(label)
		labels.append(label)
	readiness.position=Vector2(80,309)
	readiness.add_theme_font_override("font",FONT)
	readiness.add_theme_font_size_override("font_size",15)
	readiness.add_theme_constant_override("outline_size",3)
	readiness.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(readiness)
	set_process(false)

func set_loadout(slots: Array) -> void:
	if not is_node_ready(): return
	if not is_same(slots,installed):
		installed=slots
		grouped=[[],[]]
		specials.clear()
		var names := [PackedStringArray(),PackedStringArray()]
		for slot in slots:
			if slot.id=="None" or slot.data.is_empty(): continue
			if preload("res://race/mount_layout.gd").special(slot.id):
				specials.append(slot)
				continue
			var channel:=1 if slot.channel=="secondary" else 0
			grouped[channel].append(slot)
			names[channel].append(str(slot.data.get("name",slot.id)).trim_suffix(" (BR5)").to_upper())
		var scrolling:=false
		for i in 2:
			var title: String=" + ".join(names[i])
			if labels[i].text!=title:
				labels[i].text=title
				labels[i].reset_size()
				labels[i].position.x=0
				elapsed[i]=0.0
			scrolling=scrolling or labels[i].size.x>lanes[i].size.x
		set_process(scrolling)
	readiness.visible=not specials.is_empty()
	if readiness.visible:
		var wait:=INF
		for slot in specials: wait=minf(wait,slot.get("rearm",0.0))
		readiness.text="V   SPECIAL READY" if wait<=0 else "V   SPECIAL  %ds"%ceili(wait)
	for i in 2:
		var best: Dictionary={}
		for slot in grouped[i]:
			if best.is_empty() or slot.ammo>best.ammo: best=slot
		var amount:=int(best.get("ammo",-1))
		var clips:=int(best.get("clips",0))
		var warning: bool=not best.is_empty() and not best.unlimited and clips<=0 and amount<=maxi(1,floori(best.capacity*0.2))
		if amount!=rounds[i] or clips!=reserves[i] or warning!=low[i]:
			rounds[i]=amount
			reserves[i]=clips
			low[i]=warning
			queue_redraw()

func _process(delta: float) -> void:
	if not is_visible_in_tree(): return
	for i in 2:
		var overflow:=labels[i].size.x-lanes[i].size.x
		if overflow<=0: continue
		# Dwell at each end so the first and last gun names can be read in full.
		var travel:=overflow/32.0
		elapsed[i]=fmod(elapsed[i]+delta,travel+2.6)
		labels[i].position.x=-minf(overflow,maxf(0,elapsed[i]-1.3)*32)

func _draw() -> void:
	for i in 2:
		if rounds[i]<0: continue
		var key: String=PLATES[i]
		draw_mesh(sprite_mesh(key),ATLAS,placement(key))
		draw_mesh(sprite_mesh("InterfaceAmmoSlots%d"%clampi(reserves[i],0,10)),ATLAS,placement(key+"Slots"))
		var first:=placement(key+"CounterPosition1")
		var second:=placement(key+"CounterPosition2")
		var pitch:=second.origin.x-first.origin.x
		var centre:=(first.origin.x+second.origin.x)*0.5
		var digits:="%02d"%rounds[i]
		var scale_x:=2.0/digits.length()
		var tint:=Color8(220,30,30) if low[i] else Color.WHITE
		for j in digits.length():
			var glyph:=first
			glyph.x*=scale_x
			glyph.origin.x=centre+(float(j)-(digits.length()-1)*0.5)*pitch*scale_x
			draw_mesh(sprite_mesh("InterfaceNumbersDigital"+digits[j]),ATLAS,glyph,tint)
