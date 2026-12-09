extends RefCounted

## Shared optics for both the downward designation camera and forward missile camera.
static func draw(canvas: Control, eye: Camera3D, arena, color: Color) -> void:
	if not is_instance_valid(arena) or not eye.is_inside_tree() or canvas.size.x <= 0 or canvas.size.y <= 0: return
	var scale_2d := canvas.size / eye.get_viewport().get_visible_rect().size.max(Vector2.ONE)
	var planes := eye.get_frustum()
	for car in arena.rigs:
		if not is_instance_valid(car) or not car.is_visible_in_tree() or car.health <= 0: continue
		var collider := car.get_node_or_null("Collider") as CollisionShape3D
		if not collider or not collider.shape: continue
		var shape := collider.shape
		if not shape.has_meta("orbital_box"):
			shape.set_meta("orbital_box",shape.get_debug_mesh().get_aabb())
		var box: AABB = shape.get_meta("orbital_box")
		var pose := collider.get_global_transform_interpolated()
		var bounds := pose * box
		var visible := true
		for plane in planes:
			var radius: float = plane.normal.abs().dot(bounds.size * 0.5)
			if plane.distance_to(bounds.get_center()) > radius:
				visible = false
				break
		if not visible: continue
		var rect := project_box(eye, pose, box, scale_2d)
		if rect.has_area() and rect.intersects(Rect2(Vector2.ZERO, canvas.size)):
			draw_corners(canvas,rect.grow(2.0),color)

static func project_box(eye: Camera3D, pose: Transform3D, box: AABB, scale_2d: Vector2) -> Rect2:
	var camera_pose := eye.get_camera_transform()
	var local_pose := camera_pose.affine_inverse() * pose
	var near_z := -eye.near
	var local_box := local_pose * box
	if local_box.position.z > near_z: return Rect2()
	var clipped := local_box.end.z > near_z
	var rect := Rect2()
	var started := false
	for i in 8:
		var corner := box.get_endpoint(i)
		var a := local_pose * corner
		if a.z > near_z: continue
		var point := eye.unproject_position(pose * corner) * scale_2d
		if started: rect = rect.expand(point)
		else:
			rect = Rect2(point,Vector2.ZERO)
			started = true
		if not clipped: continue
		# Clip edges crossing the near plane rather than projecting a point behind the missile.
		for bit in [1,2,4]:
			var b := local_pose * box.get_endpoint(i ^ int(bit))
			if b.z <= near_z: continue
			var edge := a.lerp(b, (near_z-a.z)/(b.z-a.z))
			rect = rect.expand(eye.unproject_position(camera_pose * edge) * scale_2d)
	return rect

static func draw_corners(canvas: Control, box: Rect2, color: Color) -> void:
	var arm := (box.size * 0.26).min(Vector2(6,6))
	for side: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.DOWN, Vector2.ONE]:
		var corner := box.position + box.size * side
		var inward := (Vector2.ONE - side * 2.0) * arm
		canvas.draw_polyline(PackedVector2Array([corner + Vector2(inward.x,0), corner, corner + Vector2(0,inward.y)]),color,1.0,true)
