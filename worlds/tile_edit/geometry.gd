extends RefCounted

const Parts:=preload("parts.gd")
const Recipe:=preload("recipe.gd")
const Warp:=preload("deformation.gd")

static func point(a: Array,i: int,warp_pose: Transform3D,pose_normals: Basis) -> Array:
	var uv2=a[Mesh.ARRAY_TEX_UV2]
	return [warp_pose*a[Mesh.ARRAY_VERTEX][i],(pose_normals*a[Mesh.ARRAY_NORMAL][i]).normalized(),a[Mesh.ARRAY_TEX_UV][i],uv2[i] if uv2!=null else Vector2.ZERO]

static func middle(a: Array,b: Array) -> Array:
	return [(a[0]+b[0])*0.5,(a[1]+b[1]).normalized(),(a[2]+b[2])*0.5,(a[3]+b[3])*0.5]

static func triangle(builder: SurfaceTool, v: Array, warp: Warp, bend: bool, swap_uv: bool, pivot: Vector3, depth:=0) -> void:
	if bend and depth<14:
		var split:=-1
		var longest:=0.0
		for i in 3:
			var a:Vector3=v[i][0]
			var b:Vector3=v[(i+1)%3][0]
			var length:=a.distance_squared_to(b)
			if length>longest and warp.split_edge(a,b):
				longest=length
				split=i
		if split<0:
			# A narrow brush can land entirely inside a big original terrain polygon.
			for brush in warp.brushes:
				var p:=Vector2(brush[0],brush[1])
				var a:Vector3=v[0][0];var b:Vector3=v[1][0];var c:Vector3=v[2][0]
				if not Geometry2D.point_is_inside_triangle(p,Vector2(a.x,a.z),Vector2(b.x,b.z),Vector2(c.x,c.z)): continue
				for i in 3:
					var d:float=v[i][0].distance_squared_to(v[(i+1)%3][0])
					if d>maxf(longest,pow(maxf(2,brush[2]*0.34),2)): longest=d;split=i
				break
		if split>=0:
			var a:Array=v[split];var b:Array=v[(split+1)%3];var c:Array=v[(split+2)%3]
			var m:=middle(a,b)
			triangle(builder,[a,m,c],warp,bend,swap_uv,pivot,depth+1)
			triangle(builder,[m,b,c],warp,bend,swap_uv,pivot,depth+1)
			return
	for vert in v:
		var p:Vector3=vert[0]
		builder.set_normal(vert[1])
		builder.set_uv(Vector2(p.x,p.z)/10.0 if swap_uv else vert[2])
		builder.set_uv2(vert[3])
		builder.add_vertex(p-pivot+(warp.offset(p) if bend else Vector3.ZERO))

static func transform(part: Dictionary, edit: Dictionary, warp: Warp) -> Transform3D:
	var p:=Recipe.vec(edit.p) if edit.has("p") else Vector3(part.pivot)
	var r:=Recipe.vec(edit.get("r",[0,0,0]))*PI/180
	var scale:=Recipe.vec(edit.get("s",[1,1,1]))
	return Transform3D(Basis.from_euler(r).scaled_local(scale),p+(warp.offset(p) if not part.ground else Vector3.ZERO))

static func build(tile: String, recipe: Dictionary, editing:=false, only_id:="" ) -> Node3D:
	var root:=Node3D.new()
	var warp:=Warp.new()
	warp.configure(tile,recipe)
	var batches:={}
	var surface:String=recipe.get("surface","Original")
	for id in ([only_id] if only_id!="" else Parts.ids(tile,recipe)):
		var edit:Dictionary=recipe.get(id,{})
		if edit.get("hidden",false): continue
		var part:=Parts.resolve(tile,recipe,id)
		if part.is_empty(): continue
		var pose:=transform(part,edit,warp)
		var custom:bool=part.road and surface!="Original"
		var binding:String=part.binding
		if custom: binding="Tile"+surface.replace(" ","")+"~"+binding.get_slice("~",1)+"~solid"
		var bend:bool=part.ground and warp.active
		var warp_pose:=Transform3D.IDENTITY
		var pose_normals:=Basis.IDENTITY
		var pivot:Vector3=part.pivot
		if bend:
			# A donor road or a rotated ground piece samples the brush at its placed coordinates.
			warp_pose=pose*Transform3D(Basis.IDENTITY,-pivot)
			pose_normals=warp_pose.basis.inverse().transposed()
			pivot=pose.origin
			pose=Transform3D(Basis.IDENTITY,pivot)
		var key:String=id if editing else str([part.mesh_name,binding,part.road])
		if not batches.has(key):
			var builder:=SurfaceTool.new()
			builder.begin(Mesh.PRIMITIVE_TRIANGLES)
			batches[key]={"builder":builder,"name":part.mesh_name,"binding":binding,"pose":pose if editing else Transform3D.IDENTITY,"road":part.road}
		var builder:SurfaceTool=batches[key].builder
		var a:Array=part.arrays
		var ix:PackedInt32Array=part.indices
		var local_builder:=builder
		if not editing:
			local_builder=SurfaceTool.new()
			local_builder.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in range(0,ix.size(),3):
			triangle(local_builder,[point(a,ix[i],warp_pose,pose_normals),point(a,ix[i+1],warp_pose,pose_normals),point(a,ix[i+2],warp_pose,pose_normals)],warp,bend,custom,pivot)
		if not editing: builder.append_from(local_builder.commit(),0,pose)
	for key in batches:
		var b:Dictionary=batches[key]
		var builder:SurfaceTool=b.builder
		builder.index()
		var mi:=MeshInstance3D.new()
		mi.mesh=builder.commit()
		mi.mesh.resource_name=b.name
		var mat:=StandardMaterial3D.new()
		mat.resource_name=b.binding
		mi.mesh.surface_set_material(0,mat)
		mi.transform=b.pose
		if editing: mi.set_meta("tile_part",key)
		if b.road: mi.set_meta("road_grip",recipe.get("grip",1.0))
		root.add_child(mi)
	return root
