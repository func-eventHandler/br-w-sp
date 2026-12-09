extends Control

const GREEN:=Color("#89ff9e")
const ALERT:=Color("#ff4542")
const Fonts:=preload("res://frontend/fonts/fonts.gd")
var camera:Camera3D
var car
var threats: Array=[]
var scan_in:=0.0
var beep_in:=0.0
var climb:=0.0
var previous_velocity:=Vector3.ZERO
var sampled_velocity:=false
var g_load:=1.0

func _ready() -> void:
	mouse_filter=MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)

func _process(dt: float) -> void:
	if not is_visible_in_tree() or not is_instance_valid(car): return
	scan_in-=dt
	beep_in-=dt
	climb=lerpf(climb,car.velocity.y,1-exp(-4*dt))
	if sampled_velocity:
		var acceleration:Vector3=(car.velocity-previous_velocity)/maxf(0.001,dt)
		var normal_g:float=(acceleration+Vector3.UP*9.81).dot(car.global_basis.y)/9.81
		g_load=lerpf(g_load,clampf(normal_g,-9,16),1-exp(-3*dt))
	previous_velocity=car.velocity
	sampled_velocity=true
	if scan_in<=0:
		scan_in=0.1
		threats.clear()
		var nearest:=INF
		for missile in get_tree().get_nodes_in_group("flight_hud_missiles"):
			if not missile.is_inside_tree() or missile.is_queued_for_deletion() or not missile.is_visible_in_tree(): continue
			var owner_ref: WeakRef=missile.get_meta("flight_source")
			if owner_ref.get_ref()==car: continue
			var distance:float=car.global_position.distance_to(missile.global_position)
			if distance>400: continue
			var seeker=missile.get_meta("flight_seeker") if missile.has_meta("flight_seeker") else null
			var locked:bool=seeker!=null and seeker.get_ref()==car
			threats.append([missile.global_position,locked,distance])
			if locked: nearest=minf(nearest,distance)
		if nearest<INF and beep_in<=0:
			play_warning()
			beep_in=lerpf(0.12,1.05,clampf(nearest/250.0,0,1))
	queue_redraw()

func play_warning() -> void:
	GameAudio.sfx("Homing",0)

func caption(at: Vector2,text: String,tint:=GREEN,pixels:=14) -> void:
	draw_string_outline(Fonts.DISPLAY,at,text,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels,2,Color("#132623"))
	draw_string(Fonts.DISPLAY,at,text,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels,tint)

func _draw() -> void:
	if not is_instance_valid(car) or not camera: return
	var c:=size*0.5
	var hp:=clampf(float(car.health)/maxf(1,car.max_health),0,1)
	var warning:=hp<=0.3 and fmod(Time.get_ticks_msec()/1000.0,.62)<.37
	var ink:=ALERT if warning else Color(0.44,1,0.59,0.84)
	caption(c+Vector2(-168,49),"HULL  %d / %d"%[ceili(car.health),ceili(car.max_health)],ALERT if hp<=.3 else GREEN,14)
	draw_rect(Rect2(c+Vector2(-168,55),Vector2(75,4)),Color("#233a36"))
	draw_rect(Rect2(c+Vector2(-168,55),Vector2(75*hp,4)),ink)
	if warning: caption(c+Vector2(-168,77),"HULL CRITICAL",ALERT,15)
	# The combiner stays fixed to the airframe. Only attitude and compass markings move.
	var lens:=PackedVector2Array([c+Vector2(-193,-68),c+Vector2(-155,-110),c+Vector2(155,-110),c+Vector2(193,-68),c+Vector2(168,105),c+Vector2(-168,105)])
	draw_colored_polygon(lens,Color(0.10,0.28,0.25,0.055))
	var edge:=lens.duplicate()
	edge.append(lens[0])
	draw_polyline(edge,Color(0.55,0.88,0.80,0.21),1,true)
	var basis:Basis=camera.global_basis.orthonormalized()
	var nose:Vector3=-basis.z
	var pitch:=rad_to_deg(asin(clampf(nose.y,-1,1)))
	var bank:=atan2(basis.x.y,basis.y.y)
	# Roll the pitch ladder around the fixed aircraft symbol, through inverted flight.
	draw_set_transform(c,bank,Vector2.ONE)
	for degree in range(-90,91,10):
		var y:float=(pitch-degree)*2.1
		if absf(y)>76: continue
		var width:=62.0 if degree==0 else 35.0
		draw_line(Vector2(-width,y),Vector2(-12,y),ink,1.4,true)
		draw_line(Vector2(12,y),Vector2(width,y),ink,1.4,true)
		caption(Vector2(width+5,y+4),str(degree),ink,11)
	draw_set_transform(Vector2.ZERO,0,Vector2.ONE)
	draw_polyline(PackedVector2Array([c+Vector2(-30,0),c+Vector2(-9,0),c+Vector2(0,5),c+Vector2(9,0),c+Vector2(30,0)]),GREEN,1.8,true)
	draw_circle(c,2,GREEN)
	var speed:=roundi(car.velocity.length()*3.6)
	var altitude:=roundi(car.global_position.y)
	caption(c+Vector2(-175,-7),"IAS  %03d"%speed)
	caption(c+Vector2(-175,11),"KM/H",ink,11)
	caption(c+Vector2(104,-7),"ALT  %d M"%altitude)
	caption(c+Vector2(104,11),"V/S  %+.1f M/S"%climb,ink,11)
	var hdg:=posmod(roundi(rad_to_deg(atan2(nose.x,-nose.z))),360)
	for mark in range(hdg-30,hdg+31):
		if posmod(mark,5)!=0: continue
		var point:=c+Vector2((mark-hdg)*3,-69)
		var major:=posmod(mark,10)==0
		draw_line(point,point+Vector2.DOWN*(7 if major else 4),ink,1)
		if major: caption(point+Vector2(-7,-3),"%02d"%(posmod(mark,360)/10),ink,10)
	caption(c+Vector2(-28,-91),"HDG  %03d"%hdg)
	caption(c+Vector2(-78,90),"%+.1f G     BANK %+.0f°     PITCH %+.0f°"%[g_load,rad_to_deg(bank),pitch],ink,12)
	for threat in threats:
		var local:=camera.to_local(threat[0])
		var pos:=Vector2(35 if local.x<0 else size.x-90,c.y)
		if not camera.is_position_behind(threat[0]): pos=camera.unproject_position(threat[0]).clamp(Vector2(32,34),size-Vector2(83,38))
		var arrow:="<" if local.x<0 else ">"
		caption(pos,arrow+(" LOCK" if threat[1] else " MSL"),ALERT,18)
		caption(pos+Vector2(1,13),"%d M"%roundi(threat[2]),ALERT,12)
