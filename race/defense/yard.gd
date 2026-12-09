extends RefCounted
## The four service roads and reactor apron share one heightfield with the quarry.
## This function is also used to ground equipment and spawn actors on the same surface.
const HALF := 380
const STEP := 5

static func elevation(x: float, z: float) -> float:
	var radius:=Vector2(x,z).length()
	var road_distance:=minf(absf(x),absf(z))
	var apron:=smoothstep(32,64,radius)*smoothstep(10,30,road_distance)
	var folds:=sin(x*0.042+0.8*sin(z*0.053))*cos(z*0.052)+0.4*cos((x-z)*0.073)
	var rim:=radius+17*sin(atan2(z,x)*5)+8*cos((x+z)*0.074)
	var benches:=6.0*smoothstep(82,103,rim)+10.0*smoothstep(139,167,rim)+19.0*smoothstep(215,249,rim)
	return apron*(3.3*folds+benches*(0.78+0.22*sin(x*0.031+z*0.017))) + 17*smoothstep(215,295,radius)

static func build(world: Node3D) -> void:
	var vertices:=PackedVector3Array()
	var normals:=PackedVector3Array()
	var indices:=PackedInt32Array()
	var stride:=2*HALF/STEP+1
	for row in stride:
		for col in stride:
			var x:=float(col*STEP-HALF)
			var z:=float(row*STEP-HALF)
			vertices.append(Vector3(x,elevation(x,z),z))
			normals.append(Vector3(elevation(x-1,z)-elevation(x+1,z),2,elevation(x,z-1)-elevation(x,z+1)).normalized())
			if row+1==stride or col+1==stride: continue
			var i:=row*stride+col
			indices.append_array(PackedInt32Array([i,i+1,i+stride,i+1,i+1+stride,i+stride]))
	var data:=[]
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX]=vertices
	data[Mesh.ARRAY_NORMAL]=normals
	data[Mesh.ARRAY_INDEX]=indices
	var mesh:=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,data)
	var floor_node:=StaticBody3D.new()
	floor_node.name="Quarry"
	floor_node.collision_layer=1|(1<<17)
	world.add_child(floor_node)
	var collision:=CollisionShape3D.new()
	collision.shape=mesh.create_trimesh_shape()
	floor_node.add_child(collision)
	var surface:=MeshInstance3D.new()
	surface.mesh=mesh
	var yard:=ShaderMaterial.new()
	yard.shader=preload("res://race/defense/yard.gdshader")
	yard.set_shader_parameter("asphalt",preload("res://worlds/textures/TileCityasphalt.png"))
	yard.set_shader_parameter("sand",preload("res://worlds/textures/TileSand.png"))
	surface.material_override=yard
	floor_node.add_child(surface)
	dress_quarry(world)
	preload("res://race/defense/quarry_works.gd").new().build(world, elevation)

static func prop(world, id: String, x: float,z: float, angle: float, factor:=1.0, bury:=0.0) -> void:
	var model:Node3D=world._instance(id+"_Object")
	if not model: return
	world.add_child(model)
	model.position=Vector3(x,elevation(x,z)-bury,z)
	model.rotation.y=angle
	model.scale=Vector3.ONE*factor
	world._prepare(model,true)

static func dress_quarry(world) -> void:
	var rng:=RandomNumberGenerator.new()
	rng.seed=45102
	for i in 52:
		var az:=TAU*i/52.0+rng.randf_range(-0.05,0.05)
		var r:=rng.randf_range(68,207)
		var x:=r*cos(az)
		var z:=r*sin(az)
		if minf(absf(x),absf(z))<22: continue
		var scale_factor:=rng.randf_range(0.25,0.92)
		prop(world,"Rock%d"%(i%4+1),x,z,az,scale_factor,scale_factor*1.6)
	for dir in [-1,1]:
		# Freight stacks and transmission poles sit on the shoulders outside the approach lanes.
		for i in 4:
			prop(world,"Pylon",dir*(41.0+42*i),dir*(29.0+7*i),0,0.85)
		for i in 3:
			prop(world,"ContainerYellow2" if i==1 else "ContainerRed",dir*(30.0+i*7),-dir*27.0,PI*0.5)
		prop(world,"StorageCrate",dir*32,-dir*21,dir*0.12)
		prop(world,"Pallet",dir*37,-dir*20,0)
