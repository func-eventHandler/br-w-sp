extends ScrollContainer
var goal:=Vector2.ZERO
var start:=Vector2.ZERO
var last:=Vector2.ZERO
var pending:=false
var dragging:=false
var easing:=false
var suppress_click:=false

func _input(event:InputEvent) -> void:
	if not is_visible_in_tree():
		pending=false
		dragging=false
		easing=false
		return
	var pointer:=get_local_mouse_position()
	if event is InputEventMouseButton:
		if event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_MIDDLE]:
			if event.pressed:
				if not Rect2(Vector2.ZERO,size-Vector2(12,12)).has_point(pointer): return
				pending=true
				start=pointer
				last=pointer
				easing=false
			else:
				if dragging:
					# Let the original button receive its release so it clears its pressed state.
					suppress_click=true
					set_deferred("suppress_click",false)
				pending=false
				dragging=false
		elif event.pressed and Rect2(Vector2.ZERO,size).has_point(pointer):
			var dir:=Vector2.ZERO
			match event.button_index:
				MOUSE_BUTTON_WHEEL_UP: dir=Vector2.UP
				MOUSE_BUTTON_WHEEL_DOWN: dir=Vector2.DOWN
				MOUSE_BUTTON_WHEEL_LEFT: dir=Vector2.LEFT
				MOUSE_BUTTON_WHEEL_RIGHT: dir=Vector2.RIGHT
				_: return
			if event.shift_pressed or get_v_scroll_bar().max_value<=get_v_scroll_bar().page: dir=Vector2(dir.y,dir.x) if dir.y!=0 else dir
			if not easing: goal=Vector2(scroll_horizontal,scroll_vertical)
			goal=limit(goal+dir*60*event.factor)
			easing=true
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and pending:
		if not dragging and start.distance_to(pointer)<5: return
		dragging=true
		var point:=limit(Vector2(scroll_horizontal,scroll_vertical)+last-pointer)
		scroll_horizontal=roundi(point.x)
		scroll_vertical=roundi(point.y)
		last=pointer
		get_viewport().set_input_as_handled()

func limit(p:Vector2) -> Vector2:
	var h:=get_h_scroll_bar()
	var v:=get_v_scroll_bar()
	return p.clamp(Vector2.ZERO,Vector2(maxf(0,h.max_value-h.page),maxf(0,v.max_value-v.page)))

func _process(dt:float) -> void:
	if not easing:return
	var p:=Vector2(scroll_horizontal,scroll_vertical)
	var next:=p.lerp(goal,1-exp(-16*dt))
	if next.distance_to(p)<.75 or goal.distance_to(p)<1.5:
		next=goal
		easing=false
	scroll_horizontal=roundi(next.x)
	scroll_vertical=roundi(next.y)
