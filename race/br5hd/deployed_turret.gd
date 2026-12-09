extends StaticBody3D

const Parts := preload("res://race/br5hd/parts.gd")
const Projectile := preload("res://race/br5hd/projectile.gd")
var arena
var shooter
var id: String
var spec: Dictionary
var health: float
var ammo: int
var wait: float
var aim: Node3D
var ports: Array
var cosmetic: bool
var flashes: Array=[]
var assigned_driver: Callable
var received_rounds := false

func deploy(manager, car, turret_id: String, origin: Vector3, only_visual: bool, target_driver := Callable()) -> void:
	arena=manager
	assigned_driver=target_driver
	shooter=self if assigned_driver.is_valid() else car
	id=turret_id
	cosmetic=only_visual
	spec=Parts.RULES.data.Turrets[id]
	health=spec.health
	ammo=spec.ammo
	wait=float(spec.charge)/30
	arena.add_child(self)
	global_position=origin
	if not assigned_driver.is_valid():
		var road: Dictionary=arena.trace(origin+Vector3.UP,origin+Vector3.DOWN*40,shooter)
		global_position=road.get("position",origin)
	var body:=Parts.model(id+"Base")
	add_child(body)
	aim=body.find_child(id,true,false)
	if not aim: aim=body
	ports=aim.find_children("*Fire*_Dummy","Node3D",true,false)
	if ports.is_empty(): ports=[aim]
	for port in ports:
		var flash=preload("res://race/br5hd/muzzle_flash.gd").new()
		port.add_child(flash)
		flash.configure({"MiniGunTurret":"MiniGunMuzzleFlash","RocketsTurret":"RocketsTurretMuzzleFlash"}.get(id,""))
		flashes.append(flash)
	var collider:=CollisionShape3D.new()
	var shape:=BoxShape3D.new()
	shape.size=Vector3(1,1.5,1)
	collider.shape=shape
	collider.position.y=0.75
	add_child(collider)
	collision_layer=0 if cosmetic and not assigned_driver.is_valid() else 1<<12
	if cosmetic and assigned_driver.is_valid(): set_physics_process(false)
	collision_mask=0

func _physics_process(delta: float) -> void:
	if not is_instance_valid(shooter):
		queue_free()
		return
	wait-=delta
	var enemy: Node3D
	var best: float=float(spec.searchRange)*float(spec.searchRange)
	if assigned_driver.is_valid():
		var driver=assigned_driver.call()
		if is_instance_valid(driver) and driver.visible and driver.health>0 and not driver.menu_protected and global_position.distance_squared_to(driver.global_position)<best:
			enemy=driver
	else:
		for car in arena.rigs:
			if not is_instance_valid(car) or car==shooter or not car.visible or car.health<=0: continue
			var dist:=global_position.distance_squared_to(car.global_position)
			if dist<best:
				enemy=car
				best=dist
	if not enemy: return
	var port:Node3D=ports[posmod(ammo,ports.size())]
	var dir:=port.global_position.direction_to(enemy.global_position+Vector3.UP*0.65)
	if absf(dir.y)>=0.995: return
	aim.global_basis=aim.global_basis.orthonormalized().slerp(Basis.looking_at(dir),1.0-pow(1.0-float(spec.targetSpeed),30*delta))
	var bore:=-aim.global_basis.z.normalized()
	if wait>0 or bore.dot(dir)<0.975: return
	if assigned_driver.is_valid():
		var sight: Dictionary=arena.trace(port.global_position,enemy.global_position+Vector3.UP*0.65,self)
		if not sight.is_empty() and sight.collider!=enemy: return
	wait=float(spec.rof)/30
	shoot(port,bore,enemy)
	if ammo<=0:
		if assigned_driver.is_valid(): arena.damage(self,health+1,null)
		else: take_damage(health)

func shoot(port: Node3D, bore: Vector3, enemy: Node3D) -> void:
	flashes[posmod(ammo,ports.size())].ignite()
	ammo-=1
	if id=="RocketsTurret": Projectile.new().launch(arena,shooter,"RocketsTurretRocket",port.global_position,bore,enemy,cosmetic)
	else:
		var end:=port.global_position+bore*float(spec.searchRange)
		var hit:Dictionary=arena.trace(port.global_position,end,shooter,null if shooter==self else self)
		if not hit.is_empty() and not cosmetic:
			var bullet: Dictionary=Parts.RULES.data.Projectiles.get(str(spec.get("projectile","")),{})
			arena.bullet_hit(hit,float(spec.get("damage",bullet.get("damage",1.5))),shooter)
		var line=arena.model("LaserBeam" if id=="LaserTurret" else "Bullet")
		arena.add_child(line)
		var length:=port.global_position.distance_to(hit.get("position",end))
		preload("res://race/weapon_mount.gd").draw_tracer(line,Transform3D(Basis.looking_at(bore),port.global_position),length,0.1,false)
		line.create_tween().tween_callback(line.queue_free).set_delay(0.12)
	arena.play_at("BR5_"+("RocketLauncher" if id=="RocketsTurret" else ("LaserShot" if id=="LaserTurret" else "MachineGun"))+"_SFX",port.global_position)

func present_rounds(remaining: int, bore: Vector3) -> void:
	if not bore.is_normalized() or absf(bore.y)>0.995: return
	aim.global_basis=Basis.looking_at(bore)
	if received_rounds:
		for i in mini(2,maxi(0,ammo-remaining)):
			shoot(ports[posmod(ammo,ports.size())],bore,null)
	ammo=remaining
	received_rounds=true

func take_damage(amount: float) -> void:
	if health<=0: return
	health=maxf(0,health-amount)
	if health<=0:
		arena.show_explosion(global_position,4)
		queue_free()
