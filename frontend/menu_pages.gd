extends RefCounted

const PAGES := ["Help","Stats","Achievements","Options"]
const OPTIONS := {
	"OptionsSoundOnButton":["sound",true],"OptionsSoundOffButton":["sound",false],
	"OptionsEffectsLowButton":["effects","low"],"OptionsEffectsMediumButton":["effects","medium"],"OptionsEffectsHighButton":["effects","high"],
	"OptionsBloomOnButton":["bloom",true],"OptionsBloomOffButton":["bloom",false],
	"OptionsAntialiasingOffButton":["msaa",0],"OptionsAntialiasing2xButton":["msaa",1],
	"OptionsAntialiasing4xButton":["msaa",2],"OptionsAntialiasing8xButton":["msaa",3]}
var stage
var records: SubViewport
var scroll := 0.0
var dragging := false
var slider_start := Vector3.ZERO

func prepare(menu) -> void:
	stage = menu
	dragging = false
	scroll = 0.0
	if is_instance_valid(records):
		records.queue_free()
		records = null
	var page: String = stage.page
	if page in ["Stats","Achievements"]:
		records = preload("res://frontend/menu_records.gd").new()
		stage.add_child(records)
		records.build(page)
		material(page+"Text").albedo_texture = records.get_texture()
	if page in ["Help","Stats"]:
		var handle: Node3D = stage.models[page+"Slider"]
		# Use the source handle's initial depth while resetting any old scroll.
		slider_start = handle.get_meta("rest",handle.global_position)
		handle.set_meta("rest",slider_start)
		set_scroll(0.0)

func material(id: String) -> StandardMaterial3D:
	return stage.models[id].get_surface_override_material(0)

func meshes_visible(id: String, page: String) -> bool:
	return id.begins_with(page) and not id in [page,page+"Button",page+"GlowButton"]

func choices(page: String) -> Dictionary:
	var options := {page+"BackButton":"Back"}
	if page == "Options":
		for id in OPTIONS:
			var selected := is_selected(id)
			material(id).albedo_color = Color.WHITE if selected else Color(0.55,0.55,0.55,0.6)
			if not selected:
				options[id] = id
	elif page in ["Help","Stats"]:
		options[page+"Bar"] = "Scroll"
	return options

func is_selected(id: String) -> bool:
	var pair: Array = OPTIONS[id]
	return Campaign.state.settings.get(pair[0],{"effects":"medium","bloom":false}.get(pair[0])) == pair[1]

func choose_option(id: String) -> void:
	var pair: Array = OPTIONS[id]
	Campaign.state.settings[pair[0]] = pair[1]
	Campaign.apply_settings()
	if Campaign.has_save:
		Campaign.save()
	stage.show_page("Options")

func scroll_input(event: InputEvent) -> bool:
	if not stage.page in ["Help","Stats"]: return false
	if event is InputEventMouseButton:
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_DOWN,MOUSE_BUTTON_WHEEL_UP]:
			set_scroll(scroll + (0.09 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -0.09))
			return true
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				for item in stage.hits:
					if item.id == "Scroll" and item.control.get_global_rect().has_point(stage.controls.get_global_mouse_position()):
						dragging = true
						break
			else:
				var handled := dragging
				dragging = false
				return handled
	if (event is InputEventMouseMotion or event is InputEventMouseButton) and dragging:
		for item in stage.hits:
			if item.id == "Scroll":
				var rect: Rect2 = item.control.get_global_rect()
				set_scroll((stage.controls.get_global_mouse_position().y-rect.position.y-4) / maxf(1,rect.size.y-8))
		return true
	if event is InputEventKey and event.pressed and event.keycode in [KEY_DOWN,KEY_UP,KEY_PAGEDOWN,KEY_PAGEUP]:
		var step := 0.125 if event.keycode in [KEY_PAGEDOWN,KEY_PAGEUP] else 0.035
		set_scroll(scroll + (step if event.keycode in [KEY_DOWN,KEY_PAGEDOWN] else -step))
		return true
	return false

func set_scroll(value: float) -> void:
	scroll = clampf(value,0,1)
	var page: String = stage.page
	material(page+"Text").uv1_offset.y = scroll * (0.875 if page == "Help" else 0.065)
	# FBX carries Director's Z-up conversion in the ancestor basis. The bar
	# itself defines the travel axis, even while the menu camera interpolates.
	var bar: MeshInstance3D = stage.models[page+"Bar"]
	var bounds := bar.get_aabb()
	var direction := bar.global_basis * Vector3(0,-bounds.size.y,0)
	if direction.length_squared() < 0.0001:
		direction = bar.global_basis * Vector3(0,0,-bounds.size.z)
	stage.models[page+"Slider"].global_position = slider_start + direction * (0.9375 * scroll)

