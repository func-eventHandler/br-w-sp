extends RefCounted

## Traffic paths run along road centers and can revisit the same intersection.
## Keep altitude in the connection test so a freeway overpass stays separate.
var graph := AStar3D.new()
var previous := PackedInt32Array()
var following := PackedInt32Array()

func build(region: String) -> void:
	var lanes: Array = JSON.parse_string(FileAccess.get_file_as_string("res://campaign/data/World%s_traffic.json" % region))
	var cells := {}
	for lane in lanes:
		var first := graph.get_point_count()
		var count: int = lane.points.size()
		if count < 2: continue
		for i in count:
			var a: Array = lane.points[i]
			var p := Vector3(a[0],a[1],a[2])
			var id := first+i
			graph.add_point(id,p)
			previous.append(first+posmod(i-1,count))
			following.append(first+posmod(i+1,count))
			if i>0: graph.connect_points(id-1,id)
			var cell := Vector2i(floori(p.x/9.0),floori(p.z/9.0))
			for x in range(-1,2):
				for z in range(-1,2):
					for other: int in cells.get(cell+Vector2i(x,z),[]):
						if other>=first and (id-other<=4 or count-(id-other)<=4): continue
						var q := graph.get_point_position(other)
						if absf(p.y-q.y)<2.4 and p.distance_squared_to(q)<64:
							graph.connect_points(other,id)
			if not cells.has(cell): cells[cell]=[]
			cells[cell].append(id)
		graph.connect_points(first,first+count-1)

func near_road(p: Vector3) -> bool:
	var i:=graph.get_closest_point(p)
	return i>=0 and graph.get_point_position(i).distance_squared_to(p)<38.0*38.0

func along(p: Vector3, heading: Vector3, distance: float) -> Transform3D:
	var i := graph.get_closest_point(p)
	if i<0: return Transform3D(Basis.IDENTITY,p)
	var forward := graph.get_point_position(following[i])-graph.get_point_position(previous[i])
	var step := following if forward.dot(heading)>=0 else previous
	var origin := graph.get_point_position(i)
	var direction := Vector3.FORWARD
	for n in 180:
		var next := graph.get_point_position(step[i])
		var length := origin.distance_to(next)
		if length>0.01:
			direction = origin.direction_to(next)
			if distance<=length:
				origin+=direction*distance
				break
		distance-=length
		origin=next
		i=step[i]
	direction.y=0
	if direction.length_squared()<0.001: direction=Vector3.FORWARD
	return Transform3D(Basis.looking_at(direction),origin)

func steering_point(p: Vector3, goal: Vector3, lookahead: float) -> Vector3:
	var a := graph.get_closest_point(p)
	var b := graph.get_closest_point(goal)
	if a<0 or b<0: return goal
	# The authored traffic loops leave out yards, plazas and some side streets.
	# Stay on the local surface when routing via a distant lane would lead away.
	if graph.get_point_position(a).distance_to(p)>38 or graph.get_point_position(b).distance_to(goal)>38: return goal
	var route := graph.get_point_path(a,b)
	for waypoint in route:
		if p.distance_to(waypoint)>lookahead: return waypoint
	return goal
