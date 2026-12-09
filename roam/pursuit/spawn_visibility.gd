extends RefCounted

## A diagonal view cone also works with remote cameras (rear view, orbit and freecam).
## Leave a margin for the time between the camera snapshot and the spawn packet.
static func camera_view(camera: Camera3D) -> Array:
	if not is_instance_valid(camera): return []
	var size:=camera.get_viewport().get_visible_rect().size
	var ratio:=size.x/maxf(1.0,size.y)
	if camera.keep_aspect==Camera3D.KEEP_WIDTH: ratio=1.0/maxf(0.01,ratio)
	var half_angle:=atan(tan(deg_to_rad(camera.fov)*0.5)*sqrt(1.0+ratio*ratio))
	var pose:=camera.get_camera_transform()
	return [pose.origin,-pose.basis.z,half_angle]

# Keep distant actors within the same visible range as the streets that hide them.
static func limit_draw_distance(actor: Node3D, distance: float) -> void:
	for mesh: MeshInstance3D in actor.find_children("*","MeshInstance3D",true,false):
		if mesh.visibility_range_end==0 or mesh.visibility_range_end>distance:
			mesh.visibility_range_end=distance

static func collect(hub) -> Array:
	var views: Array=[]
	var local:=camera_view(hub.get_viewport().get_camera_3d())
	if not local.is_empty(): views.append(local)
	if is_instance_valid(hub.observer):
		for peer in hub.observer.remote:
			var car=hub.observer.remote[peer]
			if not is_instance_valid(car): continue
			var view: Array=hub.observer.frames.get(peer,{}).get("pursuit_view",[])
			if view.is_empty(): view=[car.global_position+Vector3.UP*2,-car.global_basis.z,1.05]
			views.append(view)
	return views

static func hidden(space: PhysicsDirectSpaceState3D, views: Array, at: Vector3, radius: float, draw_distance: float) -> bool:
	for view in views:
		var eye: Vector3=view[0]
		var offset:=at-eye
		var distance:=offset.length()
		if distance<25.0+radius: return false
		if distance>draw_distance+radius+35: continue
		var towards:=offset/distance
		var aperture:=minf(PI,float(view[2])+deg_to_rad(13.0)+asin(minf(1.0,(radius+3.0)/distance)))
		if towards.dot(view[1])<cos(aperture): continue
		# A crest or building can hide a formation on the road ahead. Require cover
		# across its full silhouette, including both upper corners of a truck.
		var side:=towards.cross(Vector3.UP).normalized()*radius
		var up:=Vector3.UP*radius
		for point: Vector3 in [at,at+side,at-side,at+up,at+up+side,at+up-side,at-up+side,at-up-side]:
			var ray:=PhysicsRayQueryParameters3D.create(eye,point,1<<17)
			var obstruction:=space.intersect_ray(ray)
			if obstruction.is_empty() or eye.distance_to(obstruction.position)>=eye.distance_to(point)-1.0:
				return false
	return true
