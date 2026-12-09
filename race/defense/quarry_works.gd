extends RefCounted
## Quarry infrastructure uses one instanced draw per stock shape and finish.
## Foundations sit on the shoulders, clear of the four combat approaches.
var batches: Dictionary={}
var elevation: Callable
var works:=Node3D.new()

func build(world: Node3D, ground_height: Callable) -> void:
	elevation=ground_height
	works.name="QuarryWorks"
	world.add_child(works)
	var line: Array[Vector3]=[]
	for p: Vector2 in [Vector2(-55,-52),Vector2(-76,38),Vector2(-103,110)]:
		var foot:=ground(p)
		tower(foot)
		line.append(foot+Vector3.UP*18)
	for i in range(1,line.size()):
		for x:float in [-3.3,3.3]:
			var a:=line[i-1]+Vector3.RIGHT*x
			var b:=line[i]+Vector3.RIGHT*x
			var previous:=a
			for j in range(1,9):
				var t:=j/8.
				var next:=a.lerp(b,t)-Vector3.UP*3.0*(4*t*(1-t))
				beam(previous,next,.11,"Cable")
				previous=next
	for i in 3:
		silo(ground(Vector2(36.0+i*8.6,-71)),12.0+2.6*(i%2))
	for entry in [[Vector2(29,-55),Vector2(19,5)],[Vector2(-44,52),Vector2(13,6)]]:
		var base:=ground(entry[0])
		var footprint:Vector2=entry[1]
		var dim:=Vector3(footprint.x,4.2,footprint.y)
		box(base+Vector3.UP*1.8,dim,"Warehouse")
		box(base+Vector3.UP*4.05,Vector3(dim.x+.6,.3,dim.z+.6),"Steel")
		solid(base+Vector3.UP*1.8,dim)
		for j in 3:
			box(base+Vector3(dim.x*(j-1)*.30,2.4,dim.z*.50),Vector3(dim.x*.19,.74,.12),"Glass")
	flush()

func ground(p:Vector2) -> Vector3:
	return Vector3(p.x,elevation.call(p.x,p.y),p.y)

func tower(p:Vector3) -> void:
	var corners: Array[Vector3]=[Vector3(-1,0,-1),Vector3(1,0,-1),Vector3(1,0,1),Vector3(-1,0,1)]
	for i in 4:
		var c:=corners[i]
		var n:=corners[(i+1)%4]
		var foot:=p+c*2.35
		box(foot,Vector3(1.0,1.3,1.0),"Concrete")
		for tier in 3:
			var start:=p+Vector3.UP*5.7*tier
			var end:=start+Vector3.UP*5.7
			var wide:=2.35-tier*.55
			var narrow:=wide-.55
			beam(start+c*wide,end+c*narrow,.19,"Steel")
			beam(start+c*wide,end+n*narrow,.13,"Steel")
			beam(start+n*wide,end+c*narrow,.13,"Steel")
			beam(end+c*narrow,end+n*narrow,.15,"Steel")
	for h in [14.,17.2]:
		box(p+Vector3.UP*h,Vector3(7.5,.23,.36),"Steel")
		for side in [-1,1]:
			beam(p+Vector3.UP*(h-1.6),p+Vector3(side*3.4,h,0),.15,"Steel")
			box(p+Vector3(side*3.3,h+.35,0),Vector3(.32,.68,.32),"Glass")
	solid(p+Vector3.UP*2.5,Vector3(4,5,4))

func silo(p:Vector3,h:float) -> void:
	var center:=p+Vector3.UP*h*.5
	record("Drum","Concrete",Transform3D(Basis.from_scale(Vector3(7.3,h+.35,7.3)),center))
	for y in [0.11,0.42,0.77,0.96]:
		record("Drum","Steel",Transform3D(Basis.from_scale(Vector3(7.42,.25,7.42)),p+Vector3.UP*(h*y)))
	record("Cap","Warehouse",Transform3D(Basis.from_scale(Vector3(7.55,2.6,7.55)),p+Vector3.UP*(h+1.23)))
	for x in [-.29,.29]:
		beam(p+Vector3(x,.3,3.75),p+Vector3(x,h+.5,3.75),.11,"Rail")
	for j in int(h/.75):
		box(p+Vector3(0,j*.75+.38,3.75),Vector3(.65,.09,.13),"Rail")
	var collider:=CylinderShape3D.new()
	collider.radius=3.65
	collider.height=h
	add_solid(center,collider)

func box(pos:Vector3,dim:Vector3,finish:String) -> void:
	record("Box",finish,Transform3D(Basis.from_scale(dim),pos))

func beam(a:Vector3,b:Vector3,width:float,finish:String) -> void:
	var axis:=a.direction_to(b)
	var basis:=Basis(Quaternion(Vector3.UP,axis))*Basis.from_scale(Vector3(width,a.distance_to(b),width))
	record("Box",finish,Transform3D(basis,(a+b)*.5))

func record(shape:String,finish:String,pose:Transform3D) -> void:
	var key:=shape+"/"+finish
	if not batches.has(key): batches[key]=[]
	batches[key].append(pose)

func solid(center:Vector3,dimensions:Vector3) -> void:
	var shape:=BoxShape3D.new()
	shape.size=dimensions
	add_solid(center,shape)

func add_solid(center:Vector3,shape:Shape3D) -> void:
	var body:=StaticBody3D.new()
	works.add_child(body)
	body.position=center
	var collider:=CollisionShape3D.new()
	collider.shape=shape
	body.add_child(collider)

func flush() -> void:
	var colors:={"Steel":"#51575a","Rail":"#c29952","Warehouse":"#916448","Glass":"#384954","Concrete":"#9d9685","Cable":"#373431"}
	for key:String in batches:
		var kind:=key.get_slice("/",0)
		var mesh:PrimitiveMesh
		if kind=="Box": mesh=BoxMesh.new()
		else:
			var drum:=CylinderMesh.new()
			drum.height=1.0
			drum.bottom_radius=.5
			drum.top_radius=.12 if kind=="Cap" else .5
			drum.radial_segments=24
			mesh=drum
		var art:=StandardMaterial3D.new()
		art.albedo_color=Color(colors[key.get_slice("/",1)])
		art.roughness=.84
		mesh.material=art
		var mm:=MultiMesh.new()
		mm.transform_format=MultiMesh.TRANSFORM_3D
		mm.mesh=mesh
		mm.instance_count=batches[key].size()
		for i in mm.instance_count: mm.set_instance_transform(i,batches[key][i])
		var draw:=MultiMeshInstance3D.new()
		draw.multimesh=mm
		works.add_child(draw)
