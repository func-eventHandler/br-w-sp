extends RefCounted

const CATALOG := preload("res://frontend/editor/catalog.json")
const World := preload("res://worlds/world.gd")
const EVENTS := preload("res://race/data/events.json")
const ENVIRONMENTS := preload("res://worlds/environment.json")
const DIRECTORY := "user://tracks"
const HISTORY_LIMIT := 40
var data := {}
var undo_stack: Array = []
var redo_stack: Array = []
var saved := ""
var filename := ""
var carry_props := true

func new_track() -> void:
	var row: Dictionary = EVENTS.data.StreetLife1.duplicate(true)
	row.merge({"Title":"Untitled track","Goal":"Finish first.","TrackName":"EditorTrack","PrizeMoney":0,"Ticket":"","Rewards":"","Enemies":"Bullet3501"},true)
	reset({"version":1,"event":row,"environment":ENVIRONMENTS.data.StreetLife1.duplicate(true),
		"layout":{"tiles":[],"markers":{},"route":[],"route_tiles":[]}})

func reset(value: Dictionary, path := "") -> void:
	data=value
	ensure_tile_ids()
	filename=path
	undo_stack.clear()
	redo_stack.clear()
	saved=JSON.stringify(data,"",true,true)

func begin_edit() -> void:
	undo_stack.append(data.duplicate(true))
	if undo_stack.size()>HISTORY_LIMIT:
		undo_stack.pop_front()
	redo_stack.clear()

func undo() -> bool:
	if undo_stack.is_empty(): return false
	redo_stack.append(data)
	data=undo_stack.pop_back()
	return true

func redo() -> bool:
	if redo_stack.is_empty(): return false
	undo_stack.append(data)
	data=redo_stack.pop_back()
	return true

func changed() -> bool:
	return JSON.stringify(data,"",true,true)!=saved

func open_original(id: String) -> void:
	var row: Dictionary=EVENTS.data[id].duplicate(true)
	var layout: Dictionary=parse_json(World.layout_path(id))
	var env: Dictionary=ENVIRONMENTS.data[id].duplicate(true)
	var owners: Array=[]
	for v in layout.route:
		owners.append(nearest_tile(vector(v),layout.tiles))
	layout.route_tiles=owners
	reset({"version":1,"event":row,"environment":env,"layout":layout})

static func parse_json(path: String) -> Dictionary:
	var value=JSON.parse_string(FileAccess.get_file_as_string(path))
	return value if value is Dictionary else {}

static func vector(a: Array) -> Vector3:
	return Vector3(a[0],a[1],a[2])

static func xyz(v: Vector3) -> Array:
	return [snappedf(v.x,0.0001),snappedf(v.y,0.0001),snappedf(v.z,0.0001)]

static func nearest_tile(pos: Vector3, tiles: Array) -> int:
	var best:=INF
	var selected:=-1
	for i in tiles.size():
		if tiles[i][2]: continue
		var offset:=pos-vector(tiles[i][1])
		var score:=offset.length_squared()
		if score<best:
			best=score
			selected=i
	return selected

static func key(kind: String, index: int, id: String="") -> Dictionary:
	return {"kind":kind,"index":index,"id":id}

func valid(sel: Dictionary) -> bool:
	if sel.is_empty(): return false
	var values: Array=entries(sel)
	return sel.index>=0 and sel.index<values.size()

func entries(sel: Dictionary) -> Array:
	var layout: Dictionary=data.layout
	match sel.kind:
		"Tile": return layout.tiles
		"Waypoint": return layout.route
		_: return layout.markers.get(sel.id,[])

func position_of(sel: Dictionary) -> Vector3:
	var row: Array=entries(sel)[sel.index]
	return vector(row[1] if sel.kind=="Tile" else row)

func yaw_of(sel: Dictionary) -> float:
	var row: Array=entries(sel)[sel.index]
	if sel.kind=="Tile": return float(row[3]) if row.size()>3 else 0.0
	if sel.kind=="Waypoint": return 0.0
	return rad_to_deg(Basis(Quaternion(row[3],row[4],row[5],row[6]).normalized()).get_euler().y)

func tile_origin(id: String, at: Vector3, yaw: float, path_name: String, join: bool, match_height := true) -> Vector3:
	var points: Array=CATALOG.data.tiles.get(id,{}).get("routes",{}).get(path_name,[])
	if data.layout.route.is_empty(): return at
	if points.is_empty():
		if match_height: at.y=route_elevation(at)
		return at
	var offset:=Basis(Vector3.UP,deg_to_rad(yaw))*vector(points[0])
	if join:
		var joined:=vector(data.layout.route[-1])-offset
		if not match_height: joined.y=at.y
		return joined
	if match_height: at.y=route_elevation(at+offset)-offset.y
	return at

func route_elevation(at: Vector3) -> float:
	var route: Array=data.layout.route
	var best:=10000.0
	var y:=at.y
	var pos:=Vector2(at.x,at.z)
	for i in range(1,route.size()):
		var a:=vector(route[i-1])
		var b:=vector(route[i])
		var origin:=Vector2(a.x,a.z)
		var span:=Vector2(b.x-a.x,b.z-a.z)
		if span.length_squared()<0.0001: continue
		var t:=clampf((pos-origin).dot(span)/span.length_squared(),0.0,1.0)
		var dist:=pos.distance_squared_to(origin+span*t)
		if dist<best:
			best=dist
			y=lerpf(a.y,b.y,t)
	return y

func place_tile(id: String, at: Vector3, yaw: float, path_name: String, join: bool, match_height := true) -> Dictionary:
	var layout: Dictionary=data.layout
	var def: Dictionary=CATALOG.data.tiles[id]
	var points: Array=def.routes.get(path_name,[])
	var rotation:=Basis(Vector3.UP,deg_to_rad(yaw))
	at=tile_origin(id,at,yaw,path_name,join,match_height)
	var idx: int=layout.tiles.size()
	layout.tiles.append([id,xyz(at),def.deco,yaw])
	for local in points:
		layout.route.append(xyz(at+rotation*vector(local)))
		layout.route_tiles.append(idx)
	return key("Tile",idx)

func place_marker(id: String, at: Vector3, yaw: float) -> Dictionary:
	var markers: Dictionary=data.layout.markers
	if not markers.has(id): markers[id]=[]
	var row:=xyz(at)
	var q:=Quaternion(Vector3.UP,deg_to_rad(yaw))
	row.append_array([q.x,q.y,q.z,q.w])
	if id.ends_with("Start_Object") or id=="FinishLine_Object":
		markers[id]=[row]
	else:
		markers[id].append(row)
	return key("Marker",markers[id].size()-1,id)

func place_waypoint(at: Vector3, after: int=-1) -> Dictionary:
	var layout: Dictionary=data.layout
	var index: int=after+1 if after>=0 else layout.route.size()
	layout.route.insert(index,xyz(at))
	layout.route_tiles.insert(index,nearest_tile(at,layout.tiles))
	return key("Waypoint",index)

static func tile_basis(tile: Array) -> Basis:
	if tile.size()>4:
		var q: Array=tile[4]
		return Basis(Quaternion(q[0],q[1],q[2],q[3]).normalized())
	return Basis(Vector3.UP,deg_to_rad(float(tile[3]) if tile.size()>3 else 0.0))

func orientation(item: Dictionary) -> Basis:
	var row: Array=entries(item)[item.index]
	if item.kind=="Tile": return tile_basis(row)
	if item.kind=="Waypoint": return Basis.IDENTITY
	return Basis(Quaternion(row[3],row[4],row[5],row[6]).normalized())

func properties(item: Dictionary, initialize := false) -> Dictionary:
	if not valid(item): return {}
	var row: Array=entries(item)[item.index]
	var index:=5 if item.kind=="Tile" else (3 if item.kind=="Waypoint" else 7)
	if row.size()>index: return row[index]
	if not initialize: return {}
	if item.kind=="Tile":
		var angle:=yaw_of(item)
		var q:=tile_basis(row).get_rotation_quaternion()
		row.resize(5)
		row[3]=angle
		row[4]=[q.x,q.y,q.z,q.w]
	row.append({})
	return row[index]

func ensure_tile_ids() -> void:
	var seen:={}
	for i in data.layout.tiles.size():
		var options:=properties(key("Tile",i),true)
		var uid:String=options.get("tile_uid","")
		if uid.is_empty() or seen.has(uid):
			uid=str([i,data.layout.tiles[i].slice(0,5)]).sha256_text().left(16)
			while seen.has(uid): uid=uid.sha256_text().left(16)
			options.tile_uid=uid
		seen[uid]=true

func find_tile(uid: String) -> int:
	for i in data.layout.tiles.size():
		if properties(key("Tile",i)).get("tile_uid","")==uid: return i
	return -1

func expanded_selection(items: Array) -> Array:
	var keys := {}
	for item in items:
		if not valid(item): continue
		keys[item]=true
		if item.kind!="Tile": continue
		for i in data.layout.route_tiles.size():
			if data.layout.route_tiles[i]==item.index: keys[key("Waypoint",i)]=true
		if carry_props:
			for marker in nearby_markers(item.index): keys[marker]=true
	return keys.keys()

func transform_items(items: Array, origin: Vector3, delta: Vector3, turn: Basis) -> void:
	for item in expanded_selection(items):
		var row: Array=entries(item)[item.index]
		var at:=xyz(origin+turn*(position_of(item)-origin)+delta)
		if item.kind=="Tile":
			var basis:=turn*tile_basis(row)
			var q:=basis.get_rotation_quaternion().normalized()
			if row.size()<5: row.resize(5)
			row[1]=at
			row[3]=rad_to_deg(basis.get_euler().y)
			row[4]=[q.x,q.y,q.z,q.w]
		elif item.kind=="Marker":
			var q: Quaternion=turn.get_rotation_quaternion()*Quaternion(row[3],row[4],row[5],row[6]).normalized()
			at.append_array([q.x,q.y,q.z,q.w])
			if row.size()>7: at.append(row[7])
			entries(item)[item.index]=at
		else:
			if row.size()>3: at.append(row[3])
			entries(item)[item.index]=at
	for item in items:
		if item.kind=="Waypoint":
			data.layout.route_tiles[item.index]=nearest_tile(position_of(item),data.layout.tiles)

func set_pose(sel: Dictionary, at: Vector3, yaw: float) -> void:
	var origin:=position_of(sel)
	transform_items([sel],origin,at-origin,Basis(Vector3.UP,deg_to_rad(yaw-yaw_of(sel))))

func player_car(equipped: String) -> String:
	match data.event.Vehicle:
		"Plane": return "Spitfire"
		"Helicopter": return "Apache"
		"Boat": return "SpeedBoat"
	return equipped if preload("res://vehicles/vehicle_catalog.gd").resolve(equipped).family=="Cars" else "Bullet350"

func quick_grid(selected: Dictionary) -> void:
	var layout: Dictionary=data.layout
	var points:=PackedVector3Array()
	for row in layout.route: points.append(vector(row))
	var path:=preload("res://race/race_route.gd").new()
	path.setup(points,points[-1])
	var anchor:=position_of(selected)
	var offset:float=path.locate(anchor).offset
	var detached:=false
	if selected.kind=="Waypoint":
		offset=path.lengths[selected.index]
	elif selected.kind=="Tile":
		# Stacked roads can share ground coordinates. Prefer this tile's route
		# segments, falling back to the nearest road for scenery-only tiles.
		var best:=INF
		for i in range(points.size()-1):
			if layout.route_tiles[i]!=selected.index and layout.route_tiles[i+1]!=selected.index: continue
			if points[i].is_equal_approx(points[i+1]): continue
			var foot:=Geometry3D.get_closest_point_to_segment(anchor,points[i],points[i+1])
			var distance:=foot.distance_squared_to(anchor)
			if distance<best:
				best=distance
				offset=path.lengths[i]+points[i].distance_to(foot)
		if best==INF:
			# A new tile may have no waypoints assigned yet. Its model can still
			# supply a local road guide without changing the race document.
			var tile:Array=layout.tiles[selected.index]
			var basis:=tile_basis(tile)
			for lane:Array in CATALOG.data.tiles[tile[0]].routes.values():
				if lane.size()<2: continue
				var lane_points:=PackedVector3Array()
				for point in lane: lane_points.append(anchor+basis*vector(point))
				var local_path:=preload("res://race/race_route.gd").new()
				local_path.setup(lane_points,lane_points[-1])
				var near:=local_path.locate(anchor)
				if near.distance<best:
					best=near.distance
					path=local_path
					offset=near.offset
			detached=best==INF
	elif selected.kind=="Marker":
		# Keep an off-road prop near the player even when the closest AI route
		# is on the other side of the map.
		detached=path.sample(offset).origin.distance_to(anchor)>20.0
		offset-=5.0
	var length:float=path.lengths[-1]
	var inset:=minf(2.0,length*0.25)
	offset=clampf(offset,inset,length-inset)
	var rivals:=str(data.event.Enemies).split(",",false).size()
	var spacing:=6.0 if offset<length*0.5 else -6.0
	for i in range(rivals+1):
		var row_offset:=offset+spacing*ceili(i/2.0)
		var pose:=path.sample(clampf(row_offset,inset,length-inset))
		var at:=pose.origin
		if detached:
			pose=path.sample(offset)
			if selected.kind=="Tile": pose.basis=tile_basis(layout.tiles[selected.index])
			at=anchor+pose.basis.z*((5.0 if selected.kind=="Marker" else 0.0)+6.0*ceili(i/2.0))
		if i>0: at+=pose.basis.x*(2.0 if i%2 else -2.0)
		var name_id:="Player1Start_Object" if i==0 else "AI%dStart_Object" % i
		place_marker(name_id,at,rad_to_deg(atan2(pose.basis.z.x,pose.basis.z.z)))

func nearby_markers(tile_index: int) -> Array:
	var result: Array=[]
	var tiles: Array=data.layout.tiles
	for id in data.layout.markers:
		var rows: Array=data.layout.markers[id]
		for i in range(rows.size()-1,-1,-1):
			var pos:=vector(rows[i])
			var offset:=pos-vector(tiles[tile_index][1])
			if absf(offset.x)<=125.1 and absf(offset.z)<=125.1 and nearest_tile(pos,tiles)==tile_index:
				result.append(key("Marker",i,id))
	return result

func erase(sel: Dictionary) -> void:
	var layout: Dictionary=data.layout
	if sel.kind=="Tile" and carry_props:
		for marker in nearby_markers(sel.index):
			erase(marker)
	entries(sel).remove_at(sel.index)
	if sel.kind=="Tile":
		for i in range(layout.route.size()-1,-1,-1):
			if layout.route_tiles[i]==sel.index:
				layout.route.remove_at(i)
				layout.route_tiles.remove_at(i)
			elif layout.route_tiles[i]>sel.index:
				layout.route_tiles[i]-=1
	elif sel.kind=="Waypoint":
		layout.route_tiles.remove_at(sel.index)
	elif entries(sel).is_empty(): layout.markers.erase(sel.id)

func duplicate_at(sel: Dictionary, delta: Vector3) -> Dictionary:
	var at:=position_of(sel)+delta
	if sel.kind=="Waypoint": return place_waypoint(at,sel.index)
	if sel.kind=="Marker": return place_marker(sel.id,at,yaw_of(sel))
	var layout: Dictionary=data.layout
	if carry_props:
		for marker in nearby_markers(sel.index):
			if not str(marker.id).ends_with("Start_Object") and marker.id!="FinishLine_Object":
				var new_row: Array=entries(marker)[marker.index].duplicate()
				var moved:=xyz(vector(new_row)+delta)
				new_row[0]=moved[0]
				new_row[1]=moved[1]
				new_row[2]=moved[2]
				entries(marker).append(new_row)
	var row: Array=layout.tiles[sel.index].duplicate(true)
	row[1]=xyz(at)
	var index: int=layout.tiles.size()
	layout.tiles.append(row)
	for i in layout.route.size():
		if layout.route_tiles[i]==sel.index:
			layout.route.append(xyz(vector(layout.route[i])+delta))
			layout.route_tiles.append(index)
	return key("Tile",index)

func has_route() -> bool:
	var route: Array=data.layout.route
	if route.size()<2: return false
	var first:=vector(route[0])
	for i in range(1,route.size()):
		if first.distance_squared_to(vector(route[i]))>0.01: return true
	return false

func ensure_gates() -> void:
	var layout: Dictionary=data.layout
	if layout.route.size()<2: return
	for gate in ["Player1Start_Object","FinishLine_Object"]:
		if layout.markers.has(gate): continue
		var start:bool=gate=="Player1Start_Object"
		var i:int=0 if start else layout.route.size()-1
		var j:int=1 if start else i-1
		var pos:=vector(layout.route[i])
		var forward:=(vector(layout.route[j])-pos) * (1 if start else -1)
		while forward.length_squared()<0.0001 and j>0 and j<layout.route.size()-1:
			j+=1 if start else -1
			forward=(vector(layout.route[j])-pos) * (1 if start else -1)
		# Keep the chassis inside the tessellated road when the route starts on its outer edge.
		var inset:=minf(forward.length()*0.7,6.0)
		pos+=forward.normalized()*inset*(1.0 if start else -1.0)
		place_marker(gate,pos,rad_to_deg(atan2(-forward.x,-forward.z)))

func save_track() -> String:
	DirAccess.make_dir_recursive_absolute(DIRECTORY)
	if filename.is_empty():
		var title:=str(data.event.Title).validate_filename().strip_edges()
		filename=DIRECTORY+"/%s_%d.json" % [title.left(60) if not title.is_empty() else "Track",Time.get_ticks_usec()]
	var tmp:=filename+".tmp"
	var file:=FileAccess.open(tmp,FileAccess.WRITE)
	if not file: return "Could not open the track for writing."
	var serialized:=JSON.stringify(data,"",true,true)
	file.store_string(serialized)
	file.flush()
	var err:=file.get_error()
	file.close()
	if err!=OK: return error_string(err)
	err=DirAccess.rename_absolute(tmp,filename)
	if err!=OK: return error_string(err)
	saved=serialized
	return ""

static func validate(value: Variant) -> String:
	if not value is Dictionary or value.get("version")!=1: return "Expected a version 1 track."
	for root_key in value:
		if root_key not in ["version","event","environment","layout"]: return "Unknown track field."
	for field in ["event","environment","layout"]:
		if not value.get(field) is Dictionary: return "Missing "+field
	var l: Dictionary=value.layout
	if not l.get("tiles") is Array or not l.get("route") is Array or not l.get("markers") is Dictionary: return "Invalid course layout."
	if l.tiles.size()>256 or l.route.size()>8192 or l.markers.size()>512: return "Course exceeds the tile, route or prop limit."
	for layout_key in l:
		if layout_key not in ["tiles","route","route_tiles","markers"]: return "Unknown layout field."
	if not l.get("route_tiles") is Array or l.route_tiles.size()!=l.route.size(): return "Waypoint ownership does not match the route."
	var ids:={}
	for tile in l.tiles:
		if not tile is Array or tile.size()<3 or not CATALOG.data.tiles.has(tile[0]) or not numeric_row(tile[1],3): return "Unknown tile or invalid tile position."
		if tile.size()>6 or (tile.size()==6 and not valid_properties(tile[5],true)) or not tile[2] is bool: return "Invalid tile properties."
		if tile.size()>5 and tile[5].has("tile_uid"):
			if ids.has(tile[5].tile_uid):return "Duplicate tile instance ID."
			ids[tile[5].tile_uid]=true
		if tile.size()>5 and not preload("res://worlds/tile_edit/recipe.gd").valid(tile[5].get("modification",{}),tile[0]): return "Invalid tile edits."
		if tile.size()>4 and not valid_quaternion(tile[4]): return "Invalid tile orientation."
		if tile.size()>3 and not is_number(tile[3]): return "Invalid tile angle."
	for i in l.route.size():
		var point=l.route[i]
		if not point is Array or point.size() not in [3,4] or (point.size()==4 and (not valid_properties(point[3],true) or point[3].has("modification") or point[3].has("tile_uid"))) or not numeric_row(point.slice(0,3),3) or not is_number(l.route_tiles[i]): return "Invalid waypoint."
	for owner in l.route_tiles:
		if int(owner)!=owner or owner < -1 or owner>=l.tiles.size(): return "Unknown waypoint owner."
	var prop_count:=0
	for id in l.markers:
		if id not in CATALOG.data.props and id not in CATALOG.data.markers and id not in CATALOG.data.pickups: return "Unknown prop or marker."
		if not str(id).is_valid_filename() or not l.markers[id] is Array: return "Invalid marker name."
		prop_count+=l.markers[id].size()
		if prop_count>2048 or l.markers[id].is_empty(): return "Invalid number of props or grid markers."
		for marker in l.markers[id]:
			if not marker is Array or marker.size() not in [7,8] or (marker.size()==8 and not valid_properties(marker[7],false)) or not numeric_row(marker.slice(0,7),7) or not valid_quaternion(marker.slice(3,7)): return "Invalid marker transform."
	var row: Dictionary=value.event
	var driver_issue:=preload("res://race/custom_driver.gd").validate(row.get("CustomDrivers",{}))
	if not driver_issue.is_empty(): return driver_issue
	for field in row:
		if field=="CustomDrivers": continue
		if field not in EVENTS.data.StreetLife1: return "Unknown event field."
		if not is_number(row[field]) and (not row[field] is String or row[field].length()>2048): return "Invalid event value."
	for field in EVENTS.data.StreetLife1:
		if not row.has(field): return "Missing event field "+field
	if row.GameMode not in ["Battle","Trial","Destroy"]: return "Unknown game mode."
	for key_name in ["Title","Goal","Music","Enemies","EnemyBehavior","Interface","Vehicle"]:
		if not row[key_name] is String: return "Invalid event field "+key_name
	for key_name in ["PrizeMoney","Target","PrestigeTarget"]:
		if not is_number(row[key_name]) and not str(row[key_name]).is_valid_int(): return "Invalid event timing or prize."
	var env: Dictionary=value.environment
	if not numeric_row(env.get("color"),3) or not numeric_row(env.get("fog"),2): return "Invalid sky color or fog range."
	var opponents: PackedStringArray=row.Enemies.split(",",false)
	if opponents.size()>12: return "A race supports up to 12 opponents."
	for id in opponents:
		if row.get("CustomDrivers",{}).has(id.strip_edges()): continue
		if not preload("res://race/data/loadouts.json").data.has(id.strip_edges()) or id.strip_edges()=="Default": return "Unknown opponent."
	if row.Vehicle not in ["Car","Plane","Helicopter","Boat"] or row.EnemyBehavior not in ["","Battle","BattleNoRespawn","RaceOnly"]: return "Unknown vehicle or AI behaviour."
	for field in env:
		if field not in ["color","fog","sky","region","reference","night","bloom"]: return "Unknown environment field."
		if field in ["sky","region","reference","bloom"] and (not env[field] is String or env[field].length()>128 or (not env[field].is_empty() and not env[field].is_valid_filename())): return "Invalid environment ID."
	if not env.has("sky") or not str(env.sky).is_valid_filename(): return "Invalid environment."
	var known_sky:=false
	for preset in ENVIRONMENTS.data.values():
		if env.sky==preset.sky:
			known_sky=true
			break
	if not known_sky: return "Unknown sky."
	if not row.Music.is_empty():
		var known_music:=false
		for source in EVENTS.data.values():
			if row.Music==source.Music:
				known_music=true
				break
		if not known_music: return "Unknown soundtrack."
	return ""

static func valid_properties(value: Variant, tile: bool) -> bool:
	if not value is Dictionary: return false
	for field in value:
		var v=value[field]
		if field=="locked" and v is bool: continue
		if tile and field=="tile_uid" and v is String and v.length()==16 and v.is_valid_hex_number(): continue
		if tile and field=="modification" and v is Dictionary: continue
		if tile: return false
		match field:
			"scale":
				if not numeric_row(v,3) or v.min()<0.01 or v.max()>100: return false
			"explosive","impact_break","pinned","indestructible":
				if not v is bool: return false
			"material","death_sound","death_effect":
				if not v is String or v.length()>80 or (not v.is_empty() and not v.is_valid_filename()): return false
			"health","mass","explosion_radius","explosion_damage":
				if not is_number(v) or v<0 or v>1000000: return false
			_: return false
	return true

static func valid_quaternion(values: Variant) -> bool:
	if not numeric_row(values,4): return false
	return absf(Quaternion(values[0],values[1],values[2],values[3]).length_squared()-1.0)<0.02

static func validate_race(value: Variant) -> String:
	var issue:=validate(value)
	if not issue.is_empty(): return issue
	if value.layout.tiles.is_empty() or value.layout.route.size()<2: return "A race needs tiles and a route."
	var first:=vector(value.layout.route[0])
	for v in value.layout.route:
		if vector(v).distance_squared_to(first)>0.01: return ""
	return "Place at least two distinct waypoints."

static func numeric_row(row: Variant, length: int) -> bool:
	if not row is Array or row.size()!=length: return false
	for value in row:
		if not is_number(value) or absf(float(value))>1000000: return false
	return true

static func is_number(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value))


func duplicate_items(items: Array, delta: Vector3) -> Array:
	var selected := []
	var expanded:=expanded_selection(items)
	var layout: Dictionary=data.layout
	var copied_tiles: Dictionary={}
	for item in expanded:
		if item.kind!="Tile": continue
		var row: Array=entries(item)[item.index].duplicate(true)
		row[1]=xyz(position_of(item)+delta)
		copied_tiles[item.index]=layout.tiles.size()
		selected.append(key("Tile",layout.tiles.size()))
		layout.tiles.append(row)
	var points: Array=expanded.filter(func(i):return i.kind=="Waypoint")
	points.sort_custom(func(a,b):return a.index<b.index)
	for item in points:
		var owner: int=layout.route_tiles[item.index]
		if item in items: selected.append(key("Waypoint",layout.route.size()))
		layout.route.append(xyz(position_of(item)+delta)+entries(item)[item.index].slice(3))
		layout.route_tiles.append(copied_tiles.get(owner,owner))
	for item in expanded:
		if item.kind!="Marker" or str(item.id).ends_with("Start_Object") or item.id=="FinishLine_Object": continue
		var row: Array=entries(item)[item.index].duplicate()
		var pos:=xyz(position_of(item)+delta)
		for i in 3: row[i]=pos[i]
		if item in items: selected.append(key("Marker",entries(item).size(),item.id))
		entries(item).append(row)
	return selected

func erase_items(items: Array) -> void:
	var expanded:=expanded_selection(items)
	expanded.sort_custom(func(a,b):return a.index>b.index)
	# Remove child rows first; tile deletion then only renumbers the surviving owners.
	var previous:=carry_props
	carry_props=false
	for kind in ["Waypoint","Marker","Tile"]:
		for item in expanded:
			if item.kind==kind: erase(item)
	carry_props=previous
