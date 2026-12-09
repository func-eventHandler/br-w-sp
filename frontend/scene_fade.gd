extends RefCounted

## Director's [PS] Fade uses a linear black overlay on the last camera.
static func fade(layer: CanvasLayer, alpha: float, seconds: float) -> void:
	var veil := layer.get_node_or_null("SceneFade") as ColorRect
	if not veil:
		veil = ColorRect.new()
		veil.name = "SceneFade"
		veil.color = Color(0,0,0,0)
		veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
		veil.z_index = 1000
		layer.add_child(veil)
		veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if seconds <= 0.0:
		veil.color.a = alpha
		return
	var tween := veil.create_tween().set_ignore_time_scale(true)
	tween.tween_property(veil,"color:a",alpha,seconds)
	await tween.finished
