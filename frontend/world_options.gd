extends MeshInstance3D

const DIMENSIONS := Vector2(7.0,3.95)
var surface:=SubViewport.new()

func build(menu) -> void:
	layers=1<<9
	cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var quad:=QuadMesh.new()
	quad.size=DIMENSIONS
	mesh=quad
	surface.size=Vector2i(720,406)
	surface.disable_3d=true
	surface.gui_disable_input=false
	add_child(surface)
	var mat:=StandardMaterial3D.new()
	mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture=surface.get_texture()
	material_override=mat
	var panel:=PanelContainer.new()
	surface.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin:=MarginContainer.new()
	panel.add_child(margin)
	for side in ["left","right","top","bottom"]: margin.add_theme_constant_override("margin_"+side,20)
	var list:=ScrollContainer.new()
	margin.add_child(list)
	var fields:=VBoxContainer.new()
	fields.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	fields.add_theme_constant_override("separation",10)
	list.add_child(fields)
	var heading:=Label.new()
	heading.text="BR:W OPTIONS"
	heading.add_theme_font_override("font",preload("res://frontend/fonts/Bebas.ttf"))
	heading.add_theme_font_size_override("font_size",34)
	fields.add_child(heading)
	for field in ["music","vsync"]:
		var toggle:=CheckButton.new()
		toggle.text="Music" if field=="music" else "Vertical sync"
		toggle.button_pressed=Campaign.state.settings.get(field,true)
		toggle.toggled.connect(func(on):set_option(field,on))
		fields.add_child(toggle)
	var label:=Label.new()
	fields.add_child(label)
	var scale_slider:=HSlider.new()
	scale_slider.min_value=0.5
	scale_slider.max_value=3
	scale_slider.step=0.1
	scale_slider.value=Campaign.state.settings.get("render_scale",1.0)
	label.text="Render scale   %.1f×" % scale_slider.value
	scale_slider.value_changed.connect(func(v):set_option("render_scale",v);label.text="Render scale   %.1f×"%v)
	fields.add_child(scale_slider)
	for caption in ["Single player / multiplayer","Back"]:
		var button:=Button.new()
		button.text=caption
		fields.add_child(button)
		button.pressed.connect(func():
			if caption=="Back": menu.show_page("Options")
			else: menu.selected.emit("Mode picker"))
	hide()

func set_option(field: String,value) -> void:
	Campaign.state.settings[field]=value
	Campaign.apply_settings()
	if Campaign.has_save: Campaign.save()

func forward_input(event: InputEvent,cam: Camera3D) -> bool:
	if not event is InputEventMouse: return false
	var point=Plane(global_basis.z,global_position).intersects_ray(cam.project_ray_origin(event.position),cam.project_ray_normal(event.position))
	if not point is Vector3: return false
	var local:=to_local(point)
	var uv:=Vector2(local.x,-local.y)/DIMENSIONS+Vector2.ONE*0.5
	var copy:=event.duplicate() as InputEventMouse
	copy.position=uv*Vector2(surface.size)
	copy.global_position=copy.position
	surface.push_input(copy,true)
	return Rect2(Vector2.ZERO,Vector2.ONE).has_point(uv)
