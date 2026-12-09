extends Control
## Draw in feed coordinates so brackets follow the actual optics at any HUD scale.
const VISITOR := preload("res://frontend/fonts/visitor1.ttf")
const TEXT_SIZE := 8
var caption_color := Color("#b0ffb8")
var feed

func caption(at: Vector2, words: String) -> void:
	# A tight outline keeps the pixel lettering readable over pale sand and snow.
	draw_string_outline(VISITOR, at, words, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT_SIZE, 1, Color(caption_color.darkened(0.95), 0.94))
	draw_string(VISITOR, at, words, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT_SIZE, caption_color)

func _draw() -> void:
	if not is_instance_valid(feed) or not is_instance_valid(feed.eye): return
	var k := size / Vector2(feed.view.size)
	var center := size*0.5
	var green := Color("#8cf4ab")
	draw_rect(Rect2(Vector2.ONE * 0.5, size - Vector2.ONE), Color(green, 0.70), false, 1.0)
	var pts := PackedVector2Array()
	for p in feed.path:
		pts.append(feed.eye.unproject_position(p)*k)
	if pts.size() > 1:
		draw_polyline(pts, Color(0.02, 0.10, 0.035, 0.65), 2.2, true)
		draw_polyline(pts, Color("#a9f59c"), 1.1, true)
	preload("res://race/orbital/vehicle_brackets.gd").draw(self,feed.eye,feed.arena,green)
	for axis in [Vector2.UP,Vector2.DOWN,Vector2.LEFT,Vector2.RIGHT]:
		draw_line(center+axis*3.0,center+axis*9.0,green,1.0)
	var text := "HOLD V   WHEEL ZOOM   ESC CANCEL"
	if feed.drawing: text = "ROUTE   %d / %d m" % [roundi(feed.distance),roundi(feed.budget)]
	caption(Vector2(5, size.y-4), text)
	caption(Vector2(5, 10), str(feed.feed_name).to_upper() + " / LIVE")
