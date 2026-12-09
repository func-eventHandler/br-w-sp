extends CanvasLayer
## A second camera shares the driver's World3D without taking over its viewport or listener.
const FONT := preload("res://frontend/fonts/visitor1.ttf")
const HULL_LAYER := 19
const EJECTED_FEED_SECONDS := 1.0
const SIGNAL_FADE := 0.20
const SHUTDOWN := 0.16
var viewport := SubViewport.new()
var eye := Camera3D.new()
var panel := TextureRect.new()
var legends := Control.new()
var brackets := Control.new()
signal capture_lost
var browser_document: JavaScriptObject
var lock_callback: JavaScriptObject
var had_lock := false
var phosphor:=ShaderMaterial.new()
var animation: Tween
var closing:=false
var source: Node3D
var nose_offset := 0.9

func open(missile: Node3D, title: String, nose: float) -> void:
	source=missile
	nose_offset=nose
	missile.get_parent().add_child(self)
	layer=10
	if OS.has_feature("web"):
		browser_document=JavaScriptBridge.get_interface("document")
		if browser_document:
			had_lock=browser_document.pointerLockElement!=null
			lock_callback=JavaScriptBridge.create_callback(_pointer_lock_changed)
			browser_document.addEventListener("pointerlockchange",lock_callback)
	viewport.size=Vector2i(320,200)
	viewport.world_3d=missile.get_world_3d()
	viewport.handle_input_locally=false
	viewport.audio_listener_enable_3d=false
	add_child(viewport)
	viewport.add_child(eye)
	eye.near=0.07
	eye.fov=65
	eye.current=true
	eye.set_cull_mask_value(HULL_LAYER,false)
	eye.set_cull_mask_value(preload("res://worlds/world.gd").SKY_RENDER_LAYER,false)
	eye.physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF
	panel.texture=viewport.get_texture()
	panel.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	panel.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	panel.offset_left=-209
	panel.offset_right=-8
	panel.offset_top=7
	panel.offset_bottom=132
	phosphor.shader=preload("res://race/orbital/crt.gdshader")
	phosphor.set_shader_parameter("opening",0.0)
	phosphor.set_shader_parameter("signal_loss",0.0)
	animation=create_tween()
	animation.tween_property(phosphor,"shader_parameter/opening",1.0,0.22)
	panel.material=phosphor
	panel.clip_contents=true
	panel.add_child(legends)
	legends.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	legends.add_child(brackets)
	brackets.mouse_filter=Control.MOUSE_FILTER_IGNORE
	brackets.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var arena=missile.get_parent()
	brackets.draw.connect(func(): preload("res://race/orbital/vehicle_brackets.gd").draw(brackets,eye,arena,Color("#8cf4ab")))
	legends.mouse_filter=Control.MOUSE_FILTER_IGNORE
	legends.modulate.a=0.0
	animation.parallel().tween_property(legends,"modulate:a",1.0,0.12).set_delay(0.1)
	label(title.to_upper()+"  /  LIVE",Vector2(7,3),12)
	label("V  AFTERBURN    ESC  RELEASE" if title=="DFA" else "MOUSE  STEER    ESC  RELEASE",Vector2(7,108),10)
	for offset in [Vector2(-7,0),Vector2(4,0),Vector2(0,-7),Vector2(0,4)]:
		var tick:=ColorRect.new()
		tick.mouse_filter=Control.MOUSE_FILTER_IGNORE
		tick.position=Vector2(100,62)+offset
		tick.size=Vector2(4,1) if offset.y==0 else Vector2(1,4)
		tick.color=Color("#bdeaff")
		legends.add_child(tick)
	update_eye(missile.global_transform)

func end_feed(stage_ejected: bool) -> void:
	if closing: return
	closing=true
	if not is_inside_tree() or is_queued_for_deletion(): return
	if stage_ejected and is_instance_valid(source):
		eye.global_transform=source.global_transform.translated_local(Vector3.BACK*0.55)
	source=null
	if animation: animation.kill()
	animation=create_tween()
	if stage_ejected:
		# The ejected eye stays at the release point. Tighten its lens as the rocket recedes.
		animation.tween_property(eye,"fov",17.0,EJECTED_FEED_SECONDS-SIGNAL_FADE-SHUTDOWN).set_trans(Tween.TRANS_SINE)
		animation.tween_property(phosphor,"shader_parameter/signal_loss",0.95,SIGNAL_FADE)
	animation.tween_property(phosphor,"shader_parameter/opening",0.0,SHUTDOWN)
	animation.parallel().tween_property(legends,"modulate:a",0.0,0.08)
	animation.tween_callback(queue_free)

func label(value: String, at: Vector2, pixels: int) -> Label:
	var text:=Label.new()
	text.text=value
	text.position=at
	text.mouse_filter=Control.MOUSE_FILTER_IGNORE
	text.add_theme_font_override("font",FONT)
	text.add_theme_font_size_override("font_size",pixels)
	text.add_theme_color_override("font_color",Color("#c1ebff"))
	text.add_theme_constant_override("outline_size",2)
	legends.add_child(text)
	return text

func update_eye(pose: Transform3D) -> void:
	eye.global_transform=pose.translated_local(Vector3.FORWARD*nose_offset)

func _process(_delta: float) -> void:
	if is_instance_valid(source): update_eye(source.get_global_transform_interpolated())
	if brackets.is_inside_tree(): brackets.queue_redraw()

func _pointer_lock_changed(_args: Array) -> void:
	var locked:=browser_document.pointerLockElement!=null
	if had_lock and not locked: capture_lost.emit()
	had_lock=locked

func _exit_tree() -> void:
	if browser_document and lock_callback:
		browser_document.removeEventListener("pointerlockchange",lock_callback)
		lock_callback=null
		browser_document=null
