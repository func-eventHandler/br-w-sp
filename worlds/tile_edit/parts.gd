extends RefCounted

const Recipe:=preload("recipe.gd")
# Per-source islands are immutable. Keep only a handful of tile libraries resident on Web.
static var libraries: Dictionary={}
static var recent: Array=[]
static func library(tile: String) -> Dictionary:
	if not Recipe.CATALOG.data.tiles.has(tile): return {}
	recent.erase(tile)
	recent.append(tile)
	if libraries.has(tile): return libraries[tile]
	var root:Node3D=load("res://worlds/geometry/%s.glb"%tile).instantiate()
	var result:={}
	var meshes:=root.find_children("*","MeshInstance3D",true,false)
	if root is MeshInstance3D: meshes.push_front(root)
	for node: MeshInstance3D in meshes:
		for surface in node.mesh.get_surface_count():
			separate(tile,node.mesh,surface,result)
	root.free()
	libraries[tile]=result
	while recent.size()>6: libraries.erase(recent.pop_front())
	return result

static func representative(parents: PackedInt32Array,n: int) -> int:
	while parents[n]!=n:
		parents[n]=parents[parents[n]]
		n=parents[n]
	return n

static func separate(tile: String, mesh: Mesh, surface: int, result: Dictionary) -> void:
	var arrays:=mesh.surface_get_arrays(surface)
	var points:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
	var uv:PackedVector2Array=arrays[Mesh.ARRAY_TEX_UV]
	var indices:PackedInt32Array=arrays[Mesh.ARRAY_INDEX]
	if indices.is_empty():
		indices.resize(points.size())
		for i in points.size(): indices[i]=i
	var suffix:=mesh.resource_name.trim_prefix(tile+"_").trim_prefix(tile)
	var ground:=suffix.begins_with("Street") or suffix==""
	var material:=mesh.surface_get_material(surface)
	var parent:=PackedInt32Array()
	parent.resize(indices.size()/3)
	var weld:={}
	var road_flags:=PackedByteArray()
	road_flags.resize(parent.size())
	var guide:=PackedVector3Array()
	var routes:Dictionary=Recipe.CATALOG.data.tiles[tile].routes
	if not routes.is_empty(): guide=Recipe.route(tile,routes.keys()[0])
	for face in parent.size():
		parent[face]=face
		var ix:=face*3
		var a:=indices[ix]
		var b:=indices[ix+1]
		var c:=indices[ix+2]
		var road:=false
		if ground:
			var u:=(uv[a]+uv[b]+uv[c])/3.0
			if tile.begins_with("City"): road=u.x>=0.5
			elif tile.begins_with("Desert"): road=u.x>=0.5 and fposmod(u.y,1.0)>0.5
			elif tile.begins_with("Snow"): road=u.x>=0.72
			# Unmarked sand, ice and jungle tracks share their atlas with the terrain.
			if not road and not guide.is_empty():
				var mid:=(points[a]+points[b]+points[c])/3.0
				var lane:=Recipe.nearest(guide,mid)
				road=lane.distance<10 and absf(mid.y-lane.foot.y)<2.5
			road_flags[face]=int(road)
		# Weld duplicated UV and normal seams spatially. Keep road and verge independently selectable.
		for index in [a,b,c]:
			var q:=Vector3i((points[index]*100).round())
			var key:=Vector4i(q.x,q.y,q.z,int(road))
			if weld.has(key):
				var root:=representative(parent,face)
				parent[root]=representative(parent,weld[key])
			else: weld[key]=face
	var groups:={}
	for face in parent.size():
		var root:=representative(parent,face)
		if not groups.has(root): groups[root]=PackedInt32Array()
		groups[root].append(indices[3*face]);groups[root].append(indices[3*face+1]);groups[root].append(indices[3*face+2])
	for root in groups:
		var ix:PackedInt32Array=groups[root]
		var origin:=points[ix[0]]
		var box:=AABB(origin,Vector3.ZERO)
		for index in ix: box=box.expand(points[index])
		var pivot:=box.get_center()
		var category:="Scenery"
		if ground: category="Road" if road_flags[root] else "Terrain"
		elif "Buildings" in suffix: category="Building"
		elif "Transparent" in suffix or "Foilage" in suffix or "Opaque" in suffix:
			category=("Tree / foliage" if box.size.y>4.5 else "Bush / foliage") if maxf(box.size.x,box.size.z)<box.size.y*3 else "Fence / scenery"
		elif "Misc" in suffix:
			category="Railing / scenery" if maxf(box.size.x,box.size.z)>maxf(2,box.size.y*2.5) else "Street furniture"
		else: category=suffix if suffix!="" else "Scenery"
		var code:=str([mesh.resource_name,surface,Recipe.xyz(box.position),Recipe.xyz(box.end),ix.size()]).sha256_text().left(16)
		var id:="p_"+code
		while result.has(id): id+="x"
		result[id]={"id":id,"category":category,"mesh_name":mesh.resource_name,"binding":material.resource_name,
			"ground":ground or suffix.ends_with("Collision"),"road":bool(road_flags[root]),"pivot":pivot,"box":box,"arrays":arrays,"indices":ix}

static func resolve(tile: String,recipe: Dictionary,id: String) -> Dictionary:
	var edit:Dictionary=recipe.get(id,{})
	return library(edit.get("source",tile)).get(edit.get("part",id),{})

static func ids(tile: String,recipe: Dictionary) -> Array:
	var keys:=library(tile).keys()
	for id in recipe:
		if id.begins_with("i_"): keys.append(id)
	return keys
