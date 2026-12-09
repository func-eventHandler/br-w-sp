extends StaticBody3D

const Ops := preload("res://race/defense/operations.gd")
const Fonts := preload("res://frontend/fonts/fonts.gd")
var velocity := Vector3.ZERO
var health := 1200.0
var max_health := 1200.0
var menu_protected := false
var player_controlled := false
var label := Label3D.new()
var rotor := Node3D.new()
var energy:=ShaderMaterial.new()
var core_gun: Node3D
var racks := {}
var pads := {}
var race
var core_title := ""

func material(color: Color,glow:=false) -> StandardMaterial3D:
	var mat:=StandardMaterial3D.new()
	mat.albedo_color=color
	if glow:
		mat.emission_enabled=true
		mat.emission=color
		mat.emission_energy_multiplier=1.6
	return mat

func piece(parent: Node3D,shape: PrimitiveMesh,at: Vector3,mat: Material) -> MeshInstance3D:
	var item:=MeshInstance3D.new()
	item.mesh=shape
	item.material_override=mat
	parent.add_child(item)
	item.position=at
	return item

func cylinder(parent: Node3D,at: Vector3,r1: float,r2: float,h: float,mat: Material) -> MeshInstance3D:
	var shape:=CylinderMesh.new()
	shape.top_radius=r1
	shape.bottom_radius=r2
	shape.height=h
	return piece(parent,shape,at,mat)

func ring(parent: Node3D,at: Vector3,r: float,width: float,mat: Material) -> MeshInstance3D:
	var shape:=TorusMesh.new()
	shape.inner_radius=r-width
	shape.outer_radius=r
	return piece(parent,shape,at,mat)

func build(game) -> void:
	race=game
	preload("res://race/defense/yard.gd").build(race.world)
	var steel:=ShaderMaterial.new()
	steel.shader=preload("res://race/defense/reactor_surface.gdshader")
	steel.set_shader_parameter("enamel",Color("#51606a"))
	var silver:=material(Color("#91a1ac"))
	silver.metallic=0.45
	silver.roughness=0.41
	energy.shader=preload("res://race/defense/reactor_surface.gdshader")
	energy.set_shader_parameter("chamber",true)
	var charcoal:=material(Color("#303639"))
	var brass:=material(Color("#c39752"))
	cylinder(self,Vector3.UP*0.16,5.5,5.8,0.32,charcoal)
	cylinder(self,Vector3.UP*1.35,4.35,4.45,0.16,brass)
	cylinder(self,Vector3.UP*0.7,4.2,5.2,1.4,steel)
	cylinder(self,Vector3.UP*3.1,2.1,2.5,4.2,energy)
	cylinder(self,Vector3.UP*5.7,2.4,3.3,1.0,steel)
	add_child(rotor)
	for i in 6:
		var arm:=Vector3(2.8,3.3,0).rotated(Vector3.UP,i*TAU/6)
		cylinder(rotor,arm,0.34,0.57,5.2,silver)
	var beacon:=material(Color("#ff983b"),true)
	for i in 8:
		var az:=TAU*i/8.0
		var outward:=Vector3(sin(az),0,cos(az))
		var tangent:=Vector3(cos(az),0,-sin(az))
		var module:=BoxMesh.new()
		module.size=Vector3(1.05,1.05,1.3)
		var cabinet:=piece(self,module,outward*3.85+Vector3.UP*1.52,steel)
		cabinet.rotation.y=az
		for j in 3:
			var slat:=BoxMesh.new()
			slat.size=Vector3(.68,.075,.09)
			piece(self,slat,outward*4.52+Vector3.UP*(1.32+j*.21),charcoal).rotation.y=az
		for side: int in [-1,1]:
			var foot:=outward*3.8+tangent*.29*side+Vector3.UP*1.96
			var crown:=outward*2.35+tangent*.25*side+Vector3.UP*5.48
			var tube:=cylinder(self,(foot+crown)*.5,.105,.105,foot.distance_to(crown),brass)
			tube.basis=Basis(Quaternion(Vector3.UP,foot.direction_to(crown)))
		cylinder(self,outward*2.65+Vector3.UP*5.95,.13,.16,.17,beacon)
	cylinder(self,Vector3.UP*6.25,1.4,1.7,.35,charcoal)
	ring(self,Vector3.UP*6.46,1.38,.13,brass)
	for h in [1.5,2.5,3.5,4.5,5.4]: ring(self,Vector3.UP*h,3.05,0.2,steel)
	var collider:=CollisionShape3D.new()
	var hull:=CylinderShape3D.new()
	hull.radius=3.3
	hull.height=6.4
	collider.shape=hull
	collider.position.y=3.2
	add_child(collider)
	collision_layer=4
	label=sign3d(self,"",Vector3.UP*9,Color.WHITE)
	label.no_depth_test=true
	label.fixed_size=true
	label.pixel_size=0.00075
	label.font_size=42
	label.outline_size=5
	for row in [[Ops.SHOP,"SUPPLY DEPOT  [E]",Color("#f5b04e")],[Ops.SKIP,"RALLY  /  SKIP BREAK",Color("#60e5a0")]]:
		var pad:=Node3D.new()
		add_child(pad)
		pad.position=row[0]
		ring(pad,Vector3.UP*0.12,Ops.SKIP_RADIUS,0.45,material(row[2],true))
		sign3d(pad,row[1],Vector3.UP*3.9,row[2])
		pads[row[1]]=pad
	for i in 4:
		sign3d(self,["NORTH","EAST","SOUTH","WEST"][i],Ops.CARDINALS[i]*155+Vector3.UP*5,Color("#d5be87"))

func sign3d(parent: Node3D,caption: String,at: Vector3,tint: Color) -> Label3D:
	var sign_label:=Label3D.new()
	sign_label.font=Fonts.DISPLAY
	sign_label.text=caption
	sign_label.billboard=BaseMaterial3D.BILLBOARD_ENABLED
	sign_label.modulate=tint
	sign_label.pixel_size=0.032
	parent.add_child(sign_label)
	sign_label.position=at
	return sign_label

func take_damage(_amount: float) -> void:
	pass # The mission authority owns core HP. The arena calls its intercept before this node.

func site_mesh(type: String,at: Vector3) -> Node3D:
	var id:="SamSite" if type=="sam" else "MountedGun"
	var stand: Node3D=race.world._instance(id+"_Object")
	race.world._prepare(stand,false)
	add_child(stand)
	stand.position=at
	var barrel: Node3D=race.world._instance(id+"Weapon")
	race.world._prepare(barrel,false)
	stand.add_child(barrel)
	var pivot: Array=preload("res://worlds/defense_mounts.json").data[id].pivot
	barrel.position=Vector3(pivot[0],pivot[1],pivot[2])
	stand.set_meta("barrel",barrel)
	stand.scale=Vector3.ONE*0.57
	return stand

func update_readout(state: Dictionary,dt: float) -> void:
	health=state.hp
	max_health=state.max_hp
	var ratio:=clampf(health/max_health,0,1)
	var filled:=roundi(ratio*14)
	var caption:="REACTOR  %d / %d\n%s%s"%[ceili(health),int(max_health),"▰".repeat(filled),"▱".repeat(14-filled)]
	if caption!=core_title:
		energy.set_shader_parameter("integrity",ratio)
		label.text=caption
		label.modulate=Color("#ff6445") if ratio<0.3 else Color("#81efff")
		core_title=caption
	rotor.rotate_y(dt*(0.2+ratio*0.55))
	for pad in pads.values(): pad.visible=state.phase=="break"
	if state.gun>0 and not core_gun: core_gun=site_mesh("gun",Vector3.UP*6)
	for key in state.sites:
		if not racks.has(key): racks[key]=site_mesh(state.sites[key].type,state.sites[key].at)
	for key in racks.keys():
		if not state.sites.has(key):
			racks[key].queue_free()
			racks.erase(key)

func fire_visual(key: String,at: Vector3,hit: Vector3,air: bool) -> void:
	var model: Node3D=core_gun if key=="core" else racks.get(key)
	var from:=at+Vector3.UP*2.7
	if model:
		var barrel: Node3D=model.get_meta("barrel")
		from=barrel.global_position
		var aim:=from.direction_to(hit)
		if absf(aim.y)<0.995 and aim.length_squared()>0.9: barrel.look_at(hit)
	if from.distance_squared_to(hit)<0.5: return
	if air:
		var rocket=race.arena.model("Rocket")
		if not rocket: return
		race.arena.add_child(rocket)
		rocket.global_position=from
		if absf(from.direction_to(hit).y)<0.995: rocket.look_at(hit)
		var tween:Tween=rocket.create_tween()
		tween.tween_property(rocket,"global_position",hit,0.24)
		tween.tween_callback(race.arena.show_explosion.bind(hit,5.0,"GrenadeExplosion_SFX"))
		tween.tween_callback(rocket.queue_free)
	else:
		var tracer=race.arena.model("Bullet")
		race.arena.add_child(tracer)
		var direction:=from.direction_to(hit)
		var basis:=Basis.looking_at(direction,Vector3.RIGHT if absf(direction.y)>0.995 else Vector3.UP)
		preload("res://race/weapon_mount.gd").draw_tracer(tracer,Transform3D(basis,from),from.distance_to(hit),0.09,false)
		tracer.create_tween().tween_callback(tracer.queue_free).set_delay(0.11)
		race.arena.play_at("MachineGun1_SFX",from,-12.0)
