extends RefCounted

enum State { FOLLOW_ROAD, CLOSE_PURSUIT, SEARCH, RAM, AVOID, REVERSE, ROADBLOCK }
var state := State.FOLLOW_ROAD
var state_time := 0.0
var think_in := 0.0
var route_in := 0.0
var path := PackedVector3Array()
var cursor := 0
var goal := Vector3.ZERO
var speed := 0.0
var stuck_time := 0.0
var progress_at := Vector3.ZERO
var probe_left := 0.0
var probe_right := 0.0
var escape_side := 1.0
var reverse_clear := true
var ram_cooldown := 0.0
var search_point := Vector3.ZERO
var last_known := Vector3.INF
var turn := 0.0

func enter(next: State) -> void:
	if next == state: return
	if state == State.RAM: ram_cooldown = 3.0
	state = next
	state_time = 0.0
	think_in = 0.0
	route_in = 0.0

func clearance(body, origin: Vector3, direction: Vector3, distance: float, exclusions: Array[RID]) -> float:
	var query := PhysicsRayQueryParameters3D.create(origin, origin+direction*distance, 7, exclusions)
	var hit: Dictionary = body.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or hit.normal.y > 0.72: return distance
	return origin.distance_to(hit.position)

func sample_path(distance: float, origin: Vector3) -> Vector3:
	var p := origin
	for i in range(cursor,path.size()):
		var length := p.distance_to(path[i])
		if length > distance: return p.move_toward(path[i],distance)
		distance -= length
		p = path[i]
	return p

func follow_road(body, roads, destination: Vector3, cruise_speed: float) -> void:
	var p: Vector3 = body.global_position
	if route_in <= 0.0:
		route_in = 0.85 + 0.05 * (int(body.get_meta("pursuit_id")) % 5)
		path.clear()
		cursor = 0
		if roads.near_road(p) and roads.near_road(destination):
			path = roads.graph.get_point_path(roads.graph.get_closest_point(p),roads.graph.get_closest_point(destination))
	if path.size() < 2:
		goal = destination
		speed = minf(cruise_speed,24)
		return
	# Skip the closest sample once we have passed its perpendicular. This avoids
	# turning back for a waypoint between samples on a bend.
	while cursor+1 < path.size():
		var segment := path[cursor+1]-path[cursor]
		if p.distance_to(path[cursor])>4 and segment.dot(p-path[cursor])<0: break
		cursor += 1
	var ahead := clampf(5.5+absf(body.speed_mps)*0.32,6,16)
	goal = sample_path(ahead,p)
	var preview := sample_path(ahead+clampf(absf(body.speed_mps)*0.8,9,38),p)
	var bend := p.direction_to(goal).angle_to(goal.direction_to(preview)) if preview.distance_squared_to(goal)>1 else 0.0
	speed = cruise_speed/(1.0+bend*1.7)
	if cursor == path.size()-1 and p.distance_squared_to(goal)<64:
		goal = destination

func update(unit, target, known: Vector3, delta: float) -> void:
	var body = unit.body
	if unit.parked:
		enter(State.ROADBLOCK)
		body.finish_braking = true
		return
	state_time += delta
	think_in -= delta
	route_in -= delta
	ram_cooldown = maxf(0,ram_cooldown-delta)
	var p: Vector3 = body.global_position
	var weave:=float(unit.data.get("weave",0))
	if weave>0:
		var approach:=p.direction_to(known).slide(Vector3.UP)
		var strength:=weave*smoothstep(15,68,p.distance_to(known))
		known+=approach.cross(Vector3.UP)*sin(unit.age*(0.62+0.07*(unit.id%3))+unit.id)*strength*23
	var forward: Vector3 = -body.global_basis.z
	var right: Vector3 = body.global_basis.x
	if think_in <= 0:
		var step: float = 0.16 + 0.015*(unit.id%4)
		think_in = step
		var distance := p.distance_to(known)
		var excluded: Array[RID] = [body.get_rid()]
		if target is CollisionObject3D: excluded.append(target.get_rid())
		var bumper: Vector3 = p + Vector3.UP*1.1 + forward*1.4
		var reach := clampf(4.5+absf(body.speed_mps)*0.55,5,20)
		var ahead := clearance(body,bumper,forward,reach,excluded)
		probe_left = clearance(body,bumper-right*0.65,(forward-right*0.38).normalized(),reach,excluded)
		probe_right = clearance(body,bumper+right*0.65,(forward+right*0.38).normalized(),reach,excluded)
		reverse_clear = clearance(body,p+Vector3.UP-forward*1.3,-forward,4,excluded)>2.0
		if p.distance_to(progress_at)>0.65 or distance<4 or state==State.REVERSE:
			progress_at = p
			stuck_time = 0.0
		else: stuck_time += step
		var obstructed := minf(ahead,minf(probe_left,probe_right))<reach*0.70
		if state==State.REVERSE and state_time<1.1 and reverse_clear:
			pass
		elif stuck_time>1.3 and reverse_clear:
			escape_side = 1.0 if probe_right>=probe_left else -1.0
			enter(State.REVERSE)
			stuck_time = 0.0
		elif obstructed or (state==State.AVOID and state_time<0.5):
			if state!=State.AVOID: escape_side = 1.0 if probe_right>=probe_left else -1.0
			enter(State.AVOID)
		elif not unit.visible_target:
			enter(State.SEARCH)
		elif unit.role=="rhino" and distance<58 and distance>4 and ram_cooldown==0 and forward.dot(p.direction_to(known))>0.70 and (state!=State.RAM or state_time<2.1):
			enter(State.RAM)
		elif distance<(30 if state==State.CLOSE_PURSUIT else 22) and absf(known.y-p.y)<4:
			enter(State.CLOSE_PURSUIT)
		else:
			enter(State.FOLLOW_ROAD)
		match state:
			State.AVOID:
				goal = p+forward*maxf(2.0,ahead*0.6)+right*escape_side*clampf(reach*0.55,3.8,7.0)
				speed = clampf(ahead*1.3,5,15)
			State.CLOSE_PURSUIT, State.RAM:
				goal = known+target.velocity.limit_length(50)*(0.55 if state==State.RAM else 0.25)
				speed = unit.data.speed
			State.SEARCH:
				if last_known!=known or p.distance_to(search_point)<9 or not last_known.is_finite():
					search_point = known if distance>18 else unit.roads.along(p,forward,45).origin
					route_in = 0.0
				last_known = known
				follow_road(body,unit.roads,search_point,minf(unit.data.speed,25))
			State.FOLLOW_ROAD:
				follow_road(body,unit.roads,known,unit.data.speed)
	if state==State.REVERSE:
		body.pursuit_input = Vector3(-escape_side,0,1.0 if body.speed_mps > -5.0 else 0.0)
		return
	var local: Vector3 = body.to_local(goal)
	var angle := atan2(local.x,-local.z)
	turn = move_toward(turn,clampf(angle/0.75,-1,1),delta*3.4)
	var desired := maxf(4.0,speed/(1.0+absf(angle)*1.25))
	var diff := desired-float(body.speed_mps)
	body.pursuit_input = Vector3(turn,clampf(diff*0.22,0,1),clampf((-diff-1.0)*0.16,0,0.9))
