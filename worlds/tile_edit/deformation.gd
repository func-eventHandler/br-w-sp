extends RefCounted
const Recipe:=preload("recipe.gd")
var brushes: Array=[]
var lanes: Dictionary={}
var cache: Dictionary={}
var active:=false

func configure(tile: String, recipe: Dictionary) -> void:
	for key in recipe:
		var v=recipe[key]
		if key.begins_with("b_"): brushes.append(v)
		elif key.begins_with("w_"):
			if not lanes.has(v[0]): lanes[v[0]]={"points":Recipe.route(tile,v[0]),"widths":[]}
			lanes[v[0]].widths.append(Vector2(v[1],v[2]))
	for lane in lanes.values(): lane.widths.sort_custom(func(a,b):return a.x<b.x)
	active=not brushes.is_empty() or not lanes.is_empty()

func offset(p: Vector3) -> Vector3:
	if not active: return Vector3.ZERO
	var xz:=Vector2(p.x,p.z)
	if cache.has(xz): return cache[xz]
	var height:=0.0
	for b in brushes:
		var distance:=xz.distance_to(Vector2(b[0],b[1]))
		if distance<b[2]: height+=float(b[3])*(1.0-smoothstep(0,float(b[2]),distance))
	# Track cells meet at ±125 m. Keep their connector heights when sculpting near a seam.
	height*=smoothstep(0.35,5.0,125.0-maxf(absf(p.x),absf(p.z)))
	var shift:=Vector3.UP*height
	var nearest_dist:=45.0
	for lane in lanes.values():
		var info:=Recipe.nearest(lane.points,p)
		if info.distance>=nearest_dist: continue
		nearest_dist=info.distance
		var left:=Vector2(0,1)
		var right:=Vector2(1,1)
		for point: Vector2 in lane.widths:
			if point.x<=info.t: left=point
			if point.x>=info.t:
				right=point
				break
		var span:=right.x-left.x
		var width:=lerpf(left.y,right.y,clampf((float(info.t)-left.x)/span,0,1)) if span>0.0001 else left.y
		var side: Vector3=info.side
		# Move the matching shoulder and fade the displacement into surrounding terrain.
		shift=Vector3.UP*height+side*(p-info.foot).dot(side)*(width-1.0)*(1.0-smoothstep(13,45,info.distance))
	cache[xz]=shift
	return shift

func split_edge(a: Vector3,b: Vector3) -> bool:
	var aa:=Vector2(a.x,a.z)
	var bb:=Vector2(b.x,b.z)
	var length:=aa.distance_to(bb)
	if length<2.0: return false
	if not lanes.is_empty() and length>7: return true
	for brush in brushes:
		if length<=maxf(2.0,float(brush[2])*0.34): continue
		var center:=Vector2(brush[0],brush[1])
		if center.distance_to(Geometry2D.get_closest_point_to_segment(center,aa,bb))<float(brush[2])+0.75: return true
	return false
