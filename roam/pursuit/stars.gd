extends Control

var level := 0
var searching := false
var blink_elapsed := 0.0
var tint := Color("ffcb58")

func _init() -> void:
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	hide()
	set_process(false)

func display(value: int, lost: bool) -> void:
	visible=value>0
	if level==value and searching==lost: return
	level=value
	searching=lost
	blink_elapsed=0.0
	set_process(visible and lost)
	self_modulate.a=1.0
	queue_redraw()

func _process(delta: float) -> void:
	blink_elapsed=fmod(blink_elapsed+delta,0.76)
	self_modulate.a=0.25+0.75*(0.5+0.5*cos(blink_elapsed*TAU/0.76))

func _draw() -> void:
	for i in 5:
		var polygon:=PackedVector2Array()
		for j in 10:
			var angle:=j*PI/5.0-PI/2
			var radius:=7.4 if j%2==0 else 3.45
			polygon.append(Vector2(8+i*17,8)+Vector2(cos(angle),sin(angle))*radius)
		var fill:=Color("45484ad0")
		if i<level: fill=Color("dfd2ad") if searching else tint
		draw_colored_polygon(polygon,fill)
		polygon.append(polygon[0])
		draw_polyline(polygon,Color("221c1b"),1.2,true)
