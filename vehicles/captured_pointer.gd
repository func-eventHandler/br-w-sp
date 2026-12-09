extends RefCounted

## Captured motion is delivered in physical pixels. Keep sensitivity independent of
## canvas stretch and discard the half-window jumps produced by pointer recentering.
static func movement(event: InputEventMouseMotion, viewport: Viewport, screen_pixels := false) -> Vector2:
	var scale := viewport.get_final_transform().get_scale()
	var raw := event.screen_relative
	var logical := event.relative if raw.is_zero_approx() else raw / scale
	var bounds := viewport.get_visible_rect().size
	if absf(logical.x) >= bounds.x * 0.45 or absf(logical.y) >= bounds.y * 0.45:
		return Vector2.ZERO
	return logical * scale if screen_pixels else logical
