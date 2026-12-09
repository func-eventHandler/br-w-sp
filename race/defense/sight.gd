extends Control

var car
var vignette:=ColorRect.new()
var opacity:=0.0

func _ready() -> void:
	mouse_filter=MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(vignette)
	vignette.mouse_filter=MOUSE_FILTER_IGNORE
	vignette.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var shader:=Shader.new()
	shader.code="shader_type canvas_item; void fragment(){float r=length((UV-0.5)*vec2(1.38,1.0)); COLOR=vec4(0.,0.,0.,COLOR.a*smoothstep(.18,.7,r)*.82);}"
	var mat:=ShaderMaterial.new()
	mat.shader=shader
	vignette.material=mat
	vignette.show_behind_parent=true

func _process(_dt:float) -> void:
	if not is_instance_valid(car) or not is_instance_valid(car.chase_camera): return
	opacity=car.chase_camera.scope_weight
	visible=opacity>.01
	vignette.modulate.a=opacity
	if visible: queue_redraw()

func _draw() -> void:
	if not is_instance_valid(car): return
	var center:=size*.5
	var ink:=Color(.81,.95,.89,opacity)
	var dark:=Color(.035,.05,.06,opacity)
	var gun:=str(get_parent().mission.game.loadout.get("primary",""))
	var precision:=gun in ["CD_Marksman","CD_Executioner"]
	for dir in [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]:
		var inner:Vector2=center+dir*4.0
		var outer:Vector2=center+dir*(47.0 if precision else 9.0)
		draw_line(inner,outer,dark,3,true)
		draw_line(inner,outer,ink,1,true)
		if precision:
			for i in range(1,5):
				var mid:Vector2=center+dir*i*9.0
				draw_line(mid-dir.orthogonal()*2.5,mid+dir.orthogonal()*2.5,ink,1,true)
	if precision:
		draw_arc(center,61 if gun=="CD_Executioner" else 52,0,TAU,90,dark,2,true)
	draw_circle(center,1.2,ink)
