extends RefCounted

const Car := preload("res://vehicles/vehicle.tscn")
const Gunship := preload("res://race/orbital/support_flight.gd")
const Assembly := preload("res://race/weapon_mount.gd")
const Voice := preload("res://race/spatial_voice.gd")
var body
var visual
var arena
var roads
var data: Dictionary
var role: String
var suspect: String
var id: int
var traffic_slot := -1
var mount
var pivot: Node3D
var lightbar
var gun_voice: AudioStreamPlayer3D
var weapon_slot := 0
var aircraft := false
var parked := false
var visible_target := false
var firing := false
var aim := Vector3.ZERO
var sight_wait := 0.0
var controller := preload("res://roam/pursuit/driver.gd").new()
const Crash := preload("res://race/orbital/aircraft_crash.gd")
var crash := Crash.new()
var fall_time := -1.0
var fall_pose := Transform3D.IDENTITY
var fall_speed := Vector3.ZERO
var wreck_health := 0.0
var shot_wait := 0.0
var age := 0.0
var round_index := 0
var laser_remaining := 0.0
var laser_length := 0.0
var ceiling := 0.0
var proxy_pose := Transform3D.IDENTITY
var proxy_velocity := Vector3.ZERO
var proxy_age := 0.0

func setup(manager, serial: int, kind: String, driver: String, definition: Dictionary, pose: Transform3D, replica: bool) -> void:
	arena=manager.game.arena
	roads=manager.roads
	role=kind
	id=serial
	suspect=driver
	data=definition
	parked=role in ["blocker","swat_blocker"]
	aircraft=role in ["spotter","gunship"] or data.get("airborne",false)
	body=Car.instantiate()
	body.set_meta("pursuit_id",id)
	body.skin_override=data.get("skin","")
	body.configure(data.model,1,false)
	body.transform=pose
	body.collision_layer=4
	body.collision_mask=7
	manager.add_child(body)
	body.set_physics_process(not replica and not aircraft)
	body.max_health=data.health
	body.health=body.max_health
	body.max_speed=maxf(body.max_speed,data.speed)
	visual=body.get_node("Visual")
	var weapon: String=data.weapon
	var actual: String="MiniGun" if role=="gunship" else weapon
	var kit:={"primary":"None","secondary":"None","unlimited_primary":true,"unlimited_secondary":true}
	weapon_slot=1 if preload("res://race/mount_layout.gd").channel(actual)=="secondary" and actual!="" or actual in ["GrenadeLauncher","MainGun"] else 0
	if not actual.is_empty(): kit["primary" if weapon_slot==0 else "secondary"]=actual
	if role in ["interceptor","rhino","visor"]: kit.mount_layout={"SecondaryWeapon1":actual}
	arena.register_vehicle(body,data.model,kit)
	mount=arena.rigs[body][weapon_slot].assembly
	var hull: CollisionShape3D=body.get_node("Collider")
	var roof:=Vector3(0,1.4,0)
	var width:=1.0
	if hull.shape is BoxShape3D:
		roof=hull.position+Vector3.UP*hull.shape.size.y*0.5
		width=clampf(hull.shape.size.x*0.62,0.85,1.65)
	if mount and not mount.ports.is_empty():
		pivot=mount.ports[0].get_parent()
		if data.has("weapon_position"):
			# The BR5 Rhino's stock secondary socket sits low on the rear bed.
			var p: Array=data.weapon_position
			pivot.global_position=body.to_global(Vector3(p[0],p[1],p[2]))
		elif visual.turret:
			pivot.global_position=visual.turret.global_position
			visual.turret.hide()
			# The original muzzle is parented to the baked one-piece weapon.
		elif role in ["interceptor","rhino","taurus","visor"] and pivot.position.length_squared()<0.01:
			pivot.global_position=body.to_global(roof)
	if data.get("lightbar","")=="traffic":
		lightbar=preload("res://roam/pursuit/traffic_lightbar.tscn").instantiate()
		body.add_child(lightbar)
		var bar_pos: Vector3=body.to_local(pivot.global_position) if pivot else roof
		bar_pos.z+=0.62
		if data.has("lightbar_position"):
			var p: Array=data.lightbar_position
			bar_pos=Vector3(p[0],p[1],p[2])
		lightbar.fit(bar_pos,width)
	if data.get("lightbar","")=="visor":
		preload("res://roam/pursuit/visor_lights.gd").install(visual.rig)
	if role=="gunship":
		gun_voice=Voice.new()
		body.add_child(gun_voice)
	aim=pose.origin-pose.basis.z*55
	ceiling=pose.origin.y
	manager.Visibility.limit_draw_distance(body,manager.game.world.draw_distance)
	body.reset_physics_interpolation()

func fighter_pass(target,dt: float) -> void:
	age+=dt
	var angle:float=age*0.43+id
	var goal: Vector3=target.global_position+Vector3(cos(angle)*52,19+7*cos(angle*2),sin(angle)*52)
	var prev: Vector3=body.global_position
	body.global_position=prev.move_toward(goal,dt*data.speed)
	body.velocity=(body.global_position-prev)/maxf(0.001,dt)
	if body.velocity.length_squared()>0.05: body.basis=Basis.looking_at(body.velocity.normalized(),Vector3.RIGHT if absf(body.velocity.normalized().y)>0.98 else Vector3.UP)
	aim=target.global_position+Vector3.UP*1.6
	firing=body.global_position.distance_to(aim)<85 and fmod(age,3.8)<1.1
	presentation(dt)
	fire_at_driver(target,dt)

func see(driver) -> bool:
	var start: Vector3=body.global_position+Vector3.UP*(1.65 if not aircraft else 0.5)
	var end: Vector3=driver.global_position+Vector3.UP
	var range_m:=180.0 if aircraft else 95.0
	if start.distance_squared_to(end)>range_m*range_m: return false
	var ray:=PhysicsRayQueryParameters3D.create(start,end,1)
	return body.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

func advance(delta: float, driver, chase: Dictionary) -> void:
	age+=delta
	sight_wait-=delta
	if sight_wait<=0:
		sight_wait=0.28+0.035*(id%5)
		visible_target=see(driver)
		if aircraft:
			var forward: Vector3=(-driver.global_basis.z).slide(Vector3.UP).normalized()
			var over: Vector3=driver.global_position-forward*16+forward.cross(Vector3.UP)*(24 if role=="gunship" else -20)
			var ground:=PhysicsRayQueryParameters3D.create(over+Vector3.UP*145,over,1)
			var roof: Dictionary=body.get_world_3d().direct_space_state.intersect_ray(ground)
			ceiling=maxf(driver.global_position.y+26.0,float(roof.get("position",over).y)+12.0)
	var spotted:=visible_target or role=="spotter"
	if spotted:
		chase.last=driver.global_position
		chase.hidden=0.0
	var heading: Vector3=-driver.global_basis.z
	if driver.velocity.length_squared()>16: heading=driver.velocity.normalized()
	if aircraft:
		var side:=heading.cross(Vector3.UP).normalized()
		var station: Vector3=driver.global_position-heading*16+side*(24 if role=="gunship" else -20)
		station.y=ceiling+(8 if role=="spotter" else 0)
		var old: Vector3=body.global_position
		body.global_position=old.move_toward(station,minf(data.speed,maxf(8,old.distance_to(station)*1.8))*delta)
		body.velocity=(body.global_position-old)/maxf(delta,0.001)
		var facing: Vector3=driver.global_position-body.global_position
		facing.y*=0.12
		if facing.length_squared()>0.01:
			body.basis=body.basis.slerp(Basis.looking_at(facing),1-exp(-delta*2.7)).orthonormalized()
		visual.update_parts(delta,0,0,0,false,false)
	else:
		controller.update(self,driver,chase.last,delta)
	var desired: Vector3=driver.global_position+Vector3.UP*0.8
	if role=="gunship":
		# A strafing burst tracks where the driver was. A turn can break its aim.
		aim=aim.lerp(desired,1-exp(-delta*0.85))
	elif visible_target:
		var flight_time: float=body.global_position.distance_to(desired)/100.0
		if data.weapon=="GrenadeLauncher":
			desired+=driver.velocity*flight_time+Vector3.UP*11.0*flight_time*flight_time
		aim=desired
	var distance_to_driver: float=body.global_position.distance_to(driver.global_position)
	var allowed:=visible_target and distance_to_driver<(123 if role=="gunship" else 78)
	# Leave predictable breaks between volleys, especially for the area-damage gunship.
	var cycle:=fmod(age+id*0.37,4.2)
	firing=allowed and cycle<(0.58 if role=="gunship" else 2.0) and age>1.0
	presentation(delta)
	fire_at_driver(driver,delta)

func fire_at_driver(driver,delta:float) -> void:
	if role=="gunship": gunship_fire(delta,true)
	elif mount and arena.weapons.get(data.weapon,{}).has("designation"):
		shot_wait-=delta
		if firing and shot_wait<=0:
			var lead:Vector3=driver.global_position+driver.velocity.limit_length(65)*1.7
			var across:Vector3=driver.global_basis.x.normalized()*16
			arena.orbital.fire_path(body,arena.weapons[data.weapon],PackedVector3Array([lead-across,lead+across]))
			shot_wait=18
	elif mount:
		arena.step_weapon(body,weapon_slot,firing and aligned(),delta,driver)

func aligned() -> bool:
	if not pivot: return false
	var direction:=pivot.global_position.direction_to(aim)
	return -pivot.global_basis.z.dot(direction)>0.88

func presentation(delta: float) -> void:
	if pivot and pivot.global_position.distance_squared_to(aim)>0.05:
		var direction:=pivot.global_position.direction_to(aim)
		var up:=Vector3.RIGHT if absf(direction.y)>0.99 else Vector3.UP
		pivot.global_basis=pivot.global_basis.orthonormalized().slerp(Basis.looking_at(direction,up),1-exp(-6.5*delta))
		if role=="tank":
			var local: Vector3=body.global_basis.inverse()*(-pivot.global_basis.z)
			visual.aim_tank(atan2(-local.x,-local.z))
	if lightbar: lightbar.blink()
	if data.get("siren",true) and role not in ["gunship","spotter","tank","taurus"]:
		body.get_node("Audio").patrol_siren(true)
		for i in visual.sirens.size(): visual.sirens[i].visible=(int(Time.get_ticks_msec()/150)+i)%2==0

func gunship_fire(delta: float, authoritative: bool) -> void:
	if not firing:
		shot_wait=0
		if gun_voice.playing:
			if gun_voice.stream==Gunship.FIRE:
				gun_voice.start(Gunship.RELEASE,body.global_position,-7,30,260,body)
		return
	if not gun_voice.playing or gun_voice.stream!=Gunship.FIRE: gun_voice.start(Gunship.FIRE,body.global_position,-8,32,260,body)
	shot_wait-=delta
	while shot_wait<=0:
		shot_wait+=Gunship.ROUND_INTERVAL
		var spread:=Vector3(cos(round_index*2.4),0,sin(round_index*2.4))
		Gunship.gunship_round(arena,mount,body,null,aim+spread,round_index,arena.weapons.Gunship,authoritative,1.0)
		round_index+=1

func present_replica(delta: float) -> void:
	proxy_age+=delta
	var forecast:=proxy_pose
	forecast.origin+=proxy_velocity*minf(0.18,proxy_age)
	body.global_transform=body.global_transform.interpolate_with(forecast,1-exp(-13*delta)).orthonormalized()
	body.velocity=proxy_velocity
	visual.update_parts(delta,proxy_velocity.dot(-body.global_basis.z),0,0,false,false)
	if fall_time>=0:
		crash.move_smoke(visual,false)
		return
	presentation(delta)
	if role=="gunship":
		gunship_fire(delta,false)
	elif mount and data.weapon=="Laser":
		laser_remaining=maxf(0.0,laser_remaining-delta)
		mount.laser_visual(0.95 if laser_remaining>0 else 0.0,laser_length if laser_remaining>0 else 0.0)
	elif mount and weapon_slot==0 and not str(data.weapon).begins_with("BR5_"):
		arena.set_gun_sound(mount,str(data.weapon),firing)
		shot_wait-=delta
		if firing and shot_wait<=0:
			shot_wait=0.095
			var i:int=round_index%mount.ports.size()
			var muzzle: Node3D=mount.ports[i]
			mount.flash(i,0.08)
			mount.tracer(i,muzzle.global_transform.orthonormalized(),muzzle.global_position.distance_to(aim),0.08)
			round_index+=1

func show_projectile(origin: Vector3, direction: Vector3) -> void:
	if weapon_slot!=1 or not mount: return
	var shot:=preload("res://race/ordnance.gd").new()
	shot.cosmetic=true
	shot.launch(arena,body,data.weapon,arena.weapons[data.weapon],origin,direction)
	mount.flash(0,0.10)
	arena.play_weapon_at("GrenadeLauncher1_SFX" if data.weapon=="GrenadeLauncher" else "MainGun1_SFX",body,origin)

func start_fall() -> void:
	if fall_time>=0: return
	fall_pose=body.global_transform.orthonormalized()
	fall_speed=body.velocity
	fall_time=0.0
	wreck_health=body.max_health*Crash.FALLING_HEALTH_FRACTION
	firing=false
	visible_target=false
	if gun_voice: gun_voice.stop()
	if mount: arena.set_gun_sound(mount,str(data.weapon),false)
	crash.start_smoke(visual,arena,false)

func falling_step(delta: float) -> bool:
	fall_time+=delta
	var prev: Vector3=body.global_position
	var pose:=Crash.pose_at(fall_pose,fall_speed,fall_time,false)
	var probe:=PhysicsRayQueryParameters3D.create(prev+Vector3.UP*0.1,pose.origin+Vector3.DOWN,1 | (1 << 17),[body.get_rid()])
	var hit: Dictionary=body.get_world_3d().direct_space_state.intersect_ray(probe)
	if not hit.is_empty(): pose.origin=hit.position
	body.global_transform=pose
	body.velocity=(pose.origin-prev)/delta
	visual.update_parts(delta,0,0,0,false,false)
	crash.move_smoke(visual,false)
	return not hit.is_empty() or fall_time>=20.0
