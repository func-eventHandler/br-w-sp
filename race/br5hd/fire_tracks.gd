extends MeshInstance3D
## Two rear wheel ribbons share a material and contact query. Marks are world-space
## so they survive a turn, a respawn, and the end of the weapon activation.
const LIFE := 3.2
const SAMPLE := 0.14
var strips: Array = []
var last := PackedVector3Array()
var idle := 0.0
var damage_wait := 0.0
var surface := ImmediateMesh.new()
var paint := StandardMaterial3D.new()
var owner_car: WeakRef
var arena
var cosmetic := false
var clock := 0.0

static func mark(manager,car,visual_only: bool) -> void:
	var tracks=car.get_meta("br5_fire_tracks",null) if car.has_meta("br5_fire_tracks") else null
	if not is_instance_valid(tracks) or tracks.is_queued_for_deletion():
		tracks=new()
		tracks.owner_car=weakref(car)
		tracks.arena=manager
		tracks.cosmetic=visual_only
		manager.add_child(tracks)
		car.set_meta("br5_fire_tracks",tracks)
	tracks.sample(car)

func _ready() -> void:
	mesh=surface
	cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	paint.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.blend_mode=BaseMaterial3D.BLEND_MODE_ADD
	paint.cull_mode=BaseMaterial3D.CULL_DISABLED
	paint.vertex_color_use_as_albedo=true
	paint.albedo_texture=preload("res://race/br5hd/textures/Flames_Texture.png")

func sample(car) -> void:
	var points:=PackedVector3Array()
	for wheel in car.get_node("Visual").wheels:
		if "wheel_lb" in str(wheel.name).to_lower() or "wheel_rb" in str(wheel.name).to_lower():
			points.append(wheel.global_position)
			if points.size()==2: break
	if points.size()!=2:
		points=PackedVector3Array([car.to_global(Vector3(-0.83,0.7,1.3)),car.to_global(Vector3(0.83,0.7,1.3))])
	for i in 2:
		var hit:=get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(points[i]+Vector3.UP*0.6,points[i]+Vector3.DOWN*2.7,1<<17))
		if hit.is_empty():
			last.clear()
			return
		points[i]=hit.position+hit.normal*0.07
	if last.size()==2 and idle<0.6 and points[0].distance_squared_to(last[0])<400:
		if points[0].distance_squared_to(last[0])<0.08: return
		add_strip(last,points)
	else:
		var stub: Vector3=car.global_basis.z.normalized()*0.5
		add_strip(PackedVector3Array([points[0]+stub,points[1]+stub]),points)
	last=points
	idle=0.0

func add_strip(previous: PackedVector3Array,following: PackedVector3Array) -> void:
	if cosmetic:
		strips.append([previous,following,clock,null])
		return
	var start: Vector3=(previous[0]+previous[1])*0.5
	var end: Vector3=(following[0]+following[1])*0.5
	var shape:=BoxShape3D.new()
	shape.size=Vector3(following[0].distance_to(following[1])+1.3,1.9,start.distance_to(end)+1.2)
	var query:=PhysicsShapeQueryParameters3D.new()
	query.shape=shape
	query.collide_with_areas=true
	query.collision_mask=0xffff
	var along: Vector3=(end-start).slide(Vector3.UP).normalized()
	query.transform=Transform3D(Basis.looking_at(along) if along.length_squared()>0.5 else Basis.IDENTITY,(start+end)*0.5+Vector3.UP*0.8)
	strips.append([previous,following,clock,query])

func _physics_process(dt: float) -> void:
	clock+=dt
	idle+=dt
	while not strips.is_empty() and clock-float(strips[0][2])>=LIFE: strips.pop_front()
	if strips.is_empty() and idle>LIFE:
		queue_free()
		return
	damage_wait-=dt
	if damage_wait>0 or strips.is_empty(): return
	damage_wait=SAMPLE
	surface.clear_surfaces()
	surface.surface_begin(Mesh.PRIMITIVE_TRIANGLES,paint)
	var car=owner_car.get_ref()
	var seen:={}
	for strip in strips:
		var fade:=clampf((LIFE-clock+float(strip[2]))/0.85,0,1)
		for wheel in 2:
			var a: Vector3=strip[0][wheel]
			var b: Vector3=strip[1][wheel]
			var rise:=Vector3.UP*(0.78+0.19*sin(clock*13+a.x))
			var verts:=[a,b,b+rise,a,b+rise,a+rise]
			for i in 6:
				surface.surface_set_color(Color(1.0,0.73,0.32,fade))
				surface.surface_set_uv([Vector2(0,1),Vector2(1,1),Vector2(1,0),Vector2(0,1),Vector2(1,0),Vector2.ZERO][i])
				surface.surface_add_vertex(verts[i])
		if cosmetic or not is_instance_valid(car): continue
		var query: PhysicsShapeQueryParameters3D=strip[3]
		for contact in get_world_3d().direct_space_state.intersect_shape(query,24):
			var victim=arena.damage_owner(contact.collider)
			if victim==null or victim==car or seen.has(victim): continue
			seen[victim]=true
			arena.modifiers.hit(victim,victim.global_position,Vector3.ZERO,car,{"burn":14.0})
	surface.surface_end()
