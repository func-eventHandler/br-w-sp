extends Control

var caption := Label.new()
var title: String
var previous_hud
var resume_hud := false

func open(host: Node, vehicle: Node, display_name: String) -> void:
	title=display_name.to_upper()
	var layer:=CanvasLayer.new()
	host.add_child(layer)
	layer.add_child(self)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	var game=vehicle.get_parent()
	if game:
		previous_hud=game.get("hud")
		if is_instance_valid(previous_hud):
			resume_hud=previous_hud.visible
			previous_hud.hide()
	add_child(caption)
	caption.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	caption.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	caption.offset_top=10
	caption.add_theme_font_override("font",preload("res://frontend/fonts/visitor1.ttf"))
	caption.add_theme_font_size_override("font_size",20)
	caption.add_theme_constant_override("outline_size",4)

func countdown(seconds: float) -> void:
	caption.text="[ %s ]\n%05.2f" % [title,maxf(0,seconds)]

func _draw() -> void:
	var center:=size*0.5
	var ink:=Color.WHITE
	draw_rect(Rect2(Vector2.ZERO,size),Color(0.55,0.40,0.08,0.13))
	var span:=Vector2(56,32)
	for x in [-1,1]:
		for y in [-1,1]:
			var corner:=center+Vector2(x*span.x,y*span.y)
			draw_line(corner,corner-Vector2(x*14,0),ink,1.5)
			draw_line(corner,corner-Vector2(0,y*10),ink,1.5)
	draw_circle(center,1.5,ink)

func close() -> void:
	if resume_hud and is_instance_valid(previous_hud): previous_hud.show()
	resume_hud=false
	if is_inside_tree() and not get_parent().is_queued_for_deletion(): get_parent().queue_free()

func _exit_tree() -> void:
	if resume_hud and is_instance_valid(previous_hud): previous_hud.show()
