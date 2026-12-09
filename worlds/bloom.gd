extends CanvasLayer

## The Director build's optional Bloom overlay sits below the HUD. The screen
## mip approximates StageGrabber's small capture without a second scene render.
const PRESETS := preload("res://campaign/data/bloom.json")

func configure(id: String) -> void:
	name = "CourseBloom"
	layer = -1
	var template := str(Campaign.events.get(id,{}).get("Bloom", id))
	var data: Dictionary = PRESETS.data.get(template, PRESETS.data.Default)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://worlds/bloom.gdshader")
	for key: String in ["brightness","contrast","saturation"]:
		mat.set_shader_parameter(key,float(data[key]) * 0.01)
	mat.set_shader_parameter("strength",float(data.intensity) * 0.01)
	mat.set_shader_parameter("radius",Vector2(data.blurx,data.blury))
	var rect := ColorRect.new()
	add_child(rect)
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.material = mat
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	Campaign.settings_changed.connect(refresh)
	refresh()

func refresh() -> void:
	visible = Campaign.state.settings.get("bloom",false)

