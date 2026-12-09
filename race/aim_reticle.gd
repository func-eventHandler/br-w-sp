extends Control

var kick := 0.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)

func fired() -> void:
	kick = 1.0
	set_process(true)
	queue_redraw()

func _process(delta: float) -> void:
	kick = move_toward(kick,0.0,delta*6.0)
	queue_redraw()
	if kick == 0.0: set_process(false)

func _draw() -> void:
	var gap := 3.0 + 4.0*kick
	var ink := Color(0.02,0.025,0.03,0.66)
	var light := Color.WHITE.lerp(Color(0.6,0.93,1),kick)
	for axis in [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]:
		var a: Vector2 = axis*gap
		var b: Vector2 = axis*(gap+4.0)
		draw_line(a-axis*0.65,b+axis*0.65,ink,2.4,true)
		draw_line(a,b,light,1.0)
	draw_circle(Vector2.ZERO,1.45,ink)
	draw_circle(Vector2.ZERO,0.8,light)
