extends RefCounted

var points := PackedVector3Array()
var lengths := PackedFloat32Array()
var segments := PackedVector3Array()
var inverse_square_lengths := PackedFloat64Array()
var finish_offset := 0.0

func setup(route: PackedVector3Array, finish: Vector3) -> void:
	points = route
	lengths.resize(points.size())
	segments.resize(maxi(0, points.size() - 1))
	inverse_square_lengths.resize(segments.size())
	for i in segments.size():
		segments[i] = points[i+1] - points[i]
		var squared := segments[i].length_squared()
		inverse_square_lengths[i] = 1.0 / squared if squared >= 0.0001 else 0.0
		lengths[i+1] = lengths[i] + sqrt(squared)
	# Courses that loop past the same physical spot must use the final occurrence.
	var best := INF
	for i in range(points.size()-2,-1,-1):
		var foot := Geometry3D.get_closest_point_to_segment(finish,points[i],points[i+1])
		var dist := foot.distance_squared_to(finish)
		if dist < best - 0.1:
			best = dist
			finish_offset = lengths[i] + foot.distance_to(points[i])

func locate(pos: Vector3, previous: int = -1) -> Dictionary:
	var best := INF
	var found := maxi(0,previous)
	var projected := points[found]
	var start := maxi(previous-15,0)
	var stop := mini(points.size()-1,previous+31) if previous >= 0 else points.size()-1
	for i in range(start,stop):
		var a := points[i]
		if inverse_square_lengths[i] == 0.0: continue
		var segment := segments[i]
		var fraction := clampf((pos - a).dot(segment) * inverse_square_lengths[i], 0.0, 1.0)
		var foot := a + segment * fraction
		var dist := pos.distance_squared_to(foot)
		if dist < best:
			best = dist
			found = i
			projected = foot
	return {"index":found, "distance":sqrt(best), "offset":lengths[found]+projected.distance_to(points[found]), "position":projected}

func sample(offset: float) -> Transform3D:
	var i := clampi(lengths.bsearch(offset)-1,0,points.size()-2)
	var j := i+1
	while j < points.size()-1 and points[i].distance_squared_to(points[j]) < 0.0001:
		j += 1
	var direction := points[i].direction_to(points[j])
	if direction.length_squared() < 0.001:
		direction = Vector3.FORWARD
	var t := clampf((offset-lengths[i])/maxf(0.001,lengths[j]-lengths[i]),0,1)
	return Transform3D(Basis.looking_at(direction,Vector3.UP),points[i].lerp(points[j],t))
