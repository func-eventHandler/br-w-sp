extends RefCounted

const CATALOG := preload("res://frontend/editor/catalog.json")
const SURFACES := ["Original", "City asphalt", "Desert asphalt", "Snow asphalt", "Jungle dirt", "Sand", "Grass"]
const LIMIT := 512

static func xyz(v: Vector3) -> Array:
	return [snappedf(v.x,0.001),snappedf(v.y,0.001),snappedf(v.z,0.001)]

static func vec(a: Array) -> Vector3:
	return Vector3(a[0],a[1],a[2])

static func num(x,lo: float,hi: float) -> bool:
	return (x is int or x is float) and is_finite(float(x)) and x>=lo and x<=hi

static func triple(a,lo: float,hi: float) -> bool:
	return a is Array and a.size()==3 and a.all(func(v):return num(v,lo,hi))

static func valid(r, tile := "") -> bool:
	if not r is Dictionary or r.size()>LIMIT: return false
	var brushes:=0
	var widths:=0
	var copies:=0
	for k in r:
		if not k is String or k.length()>100: return false
		var v=r[k]
		if k=="grip":
			if not num(v,0.05,4): return false
		elif k=="surface":
			if v not in SURFACES: return false
		elif k.begins_with("b_"):
			brushes+=1
			if brushes>128 or not v is Array or v.size()!=4 or not num(v[0],-2000,2000) or not num(v[1],-2000,2000) or not num(v[2],3,125) or not num(v[3],-60,60): return false
		elif k.begins_with("w_"):
			widths+=1
			if widths>64 or not v is Array or v.size()!=3 or not v[0] is String or v[0].length()>80 or not num(v[1],0,1) or not num(v[2],0.2,4): return false
			if tile!="" and not CATALOG.data.tiles[tile].routes.has(v[0]): return false
		elif k.begins_with("p_") or k.begins_with("i_"):
			if not v is Dictionary: return false
			if k.begins_with("i_"):
				copies+=1
				if copies>192 or not CATALOG.data.tiles.has(v.get("source","")) or not str(v.get("part","")).begins_with("p_") or str(v.part).length()>100: return false
			for field in v:
				match field:
					"source","part":
						if not k.begins_with("i_"): return false
					"hidden":
						if not v.hidden is bool: return false
					"p","r":
						if not triple(v[field],-5000,5000): return false
					"s":
						if not triple(v.s,0.02,50): return false
					_: return false
		else: return false
	return true

static func token(prefix: String) -> String:
	return prefix+Crypto.new().generate_random_bytes(8).hex_encode()

static func route(tile: String,name: String) -> PackedVector3Array:
	var pts:=PackedVector3Array()
	for p in CATALOG.data.tiles[tile].routes.get(name,[]): pts.append(vec(p))
	return pts

static func nearest(points: PackedVector3Array,at: Vector3) -> Dictionary:
	var best:=INF
	var closest:=Vector3.ZERO
	var tangent:=Vector3.FORWARD
	var station:=0.0
	var length:=0.0
	for i in range(1,points.size()):
		var a:=points[i-1]
		var span:=(points[i]-a).slide(Vector3.UP)
		var dist:=span.length()
		if dist<0.001: continue
		var t:=clampf((at-a).dot(span)/(dist*dist),0,1)
		var foot:=a.lerp(points[i],t)
		var score:=(at-foot).slide(Vector3.UP).length_squared()
		if score<best:
			best=score
			closest=foot
			tangent=span/dist
			station=length+dist*t
		length+=dist
	return {"t":station/maxf(0.001,length),"foot":closest,"side":tangent.cross(Vector3.UP),"distance":sqrt(best)}

static func patches(previous: Dictionary, next: Dictionary) -> Dictionary:
	var patch:={}
	for k in previous:
		if not next.has(k): patch[k]=null
	for k in next:
		if next[k]!=previous.get(k): patch[k]=next[k]
	return patch

static func apply(base: Dictionary,patch: Dictionary) -> Dictionary:
	var next:=base.duplicate()
	for k in patch:
		if patch[k]==null: next.erase(k)
		else: next[k]=patch[k]
	return next
