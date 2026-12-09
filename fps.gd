extends Label

func _process(_delta: float) -> void:
	visible = Online.fps_visible
	text = "%d" % Engine.get_frames_per_second()
