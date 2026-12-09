extends RefCounted

const Parts := preload("res://race/br5hd/parts.gd")
const Projectile := preload("res://race/br5hd/projectile.gd")
const Turret := preload("res://race/br5hd/deployed_turret.gd")
const SOUNDS := {"MiniGun":"Minigun","HomingMissiles":"HomingMissilesLaunch","DFA":"DFALaunch","Redeemer":"RedeemerLaunch","MobileRedeemer":"RedeemerLaunch","RearStriker":"StrikerLauncher","AutoGuns":"MachineGun","Flamer":"FlamethrowerBurst","FireTrail":"FlameThrower","BarrelLauncher":"GrenadeLauncher"}
const CHARGE_TIMES := {"Laser":1.0,"EnergyGun":0.5,"RailGun":0.4}

static func target(arena, owner_car: Node3D, origin: Vector3, reach: float, forward := Vector3.ZERO) -> Node3D:
	var nearest: Node3D
	var best:=reach*reach
	for car in arena.rigs:
		if car==owner_car or not is_instance_valid(car) or not car.visible or car.health<=0 or car.get("menu_protected")==true: continue
		var offset: Vector3=car.global_position-origin
		var distance:=offset.length_squared()
		if distance>=best or (not forward.is_zero_approx() and forward.dot(offset.normalized())<0.6): continue
		best=distance
		nearest=car
	return nearest

static func sound(arena, car, name: String, at: Vector3) -> void:
	arena.play_weapon_at("BR5_"+str(SOUNDS.get(name,name))+"_SFX",car,at)

# Each physical mount owns its tuned magazine, including duplicate guns.
static func spend(slot: Dictionary, amount: float) -> void:
	if slot.unlimited or amount<=0: return
	var total:=maxf(0,float(slot.ammo)+int(slot.clips)*float(slot.capacity)-amount)
	var clips:=maxi(0,ceili(total/float(slot.capacity))-1)
	slot.clips=clips
	slot.ammo=total-clips*slot.capacity

const AUTO_LOOPS := ["MiniGun","FlameThrower","Flamer","FireTrail"]
static var loops: Dictionary={}

static func loop_voice(arena, mount, id: String, key: String, active: bool) -> void:
	var bank=arena.voice_bank(mount,active)
	if not bank: return
	var mixer=arena.get_node_or_null("/root/GameAudio")
	active=active and (not mixer or mixer.effects_enabled)
	if active and not loops.has(id):
		var path:="res://race/br5hd/audio/%s_SFX.ogg"%str(SOUNDS.get(id,id))
		var sample: AudioStreamOggVorbis=load(path)
		var clip: AudioStreamOggVorbis=sample.duplicate()
		clip.loop=true
		loops[id]=clip
	bank.loop(key,loops.get(id),mount,active,-6)

static func step(arena, car, slot: Dictionary, pressed: bool, delta: float, preferred: Node3D) -> void:
	var id:=str(slot.data.br5)
	var row: Dictionary=Parts.RULES.data.Weapons[id]
	var mount=slot.assembly
	if is_instance_valid(mount.carried_missile): mount.carried_missile.visible=slot.rearm<=0
	if car.health<=0: pressed=false
	var player_owned: bool=car.player_controlled
	var guided: bool=id in Projectile.GUIDED
	var specials: Dictionary=Parts.RULES.data.SpecialWeapons
	var special: Dictionary=specials.get(id, {}) if player_owned else specials.get("AI"+id,specials.get(id,{}))
	if not special.is_empty():
		var was_active:=float(slot.get("active",0))>0
		slot["active"]=maxf(0,float(slot.get("active",0))-delta)
		var held: bool=slot.get("held",false)
		slot["held"]=pressed
		var view=mount.gunner
		if view and view.cancel_requested:
			view.cancel_requested=false
			slot.active=0.0
			slot.rearm=minf(slot.rearm,float(slot.data.get("special_cooldown",special.coolDown)))
		if slot.active==0 and pressed and (not player_owned or not held) and slot.rearm==0 and car.health>0:
			var recharge:=float(slot.data.get("special_cooldown",special.coolDown))
			if guided:
				# The projectile owns its guidance lifetime. The launcher fires once and
				# immediately starts rearming, even while the old missile is in flight.
				slot.active=delta
				slot.rearm=recharge
			else:
				slot.active=(5.0/float(slot.data.rof)) if id=="BarrelLauncher" else maxf(delta,float(special.duration))
				slot.rearm=slot.active+recharge
			slot["launched"]=false
			if view and player_owned: view.start(str(slot.data.name))
		if view:
			view.hatch(slot.active>0 and car.health>0,delta)
			if view.sight and (slot.active<=0 or car.health<=0): view.stop()
			elif view.sight: view.operate(slot.active)
		if slot.active<=0 or car.health<=0:
			if id=="AutoGuns" and was_active: mount.restore_auto_guns()
			if id in AUTO_LOOPS: loop_voice(arena,mount,id,id,false)
			return
		if guided and slot.get("launched",false): return
		if id=="FireTrail": car.fire_drive_seconds=0.2
		if view:
			if not player_owned:
				var enemy=preferred if is_instance_valid(preferred) else target(arena,car,car.global_position,float(row.range))
				if enemy: view.aim_at_point(enemy.global_position+Vector3.UP*0.7,1-exp(-delta*12))
				pressed=enemy!=null
		else: pressed=true
	var charge_time:=float(CHARGE_TIMES.get(id,0))
	if slot.data.has("rhythm_window"):
		slot.rhythm_remaining=maxf(0,float(slot.get("rhythm_remaining",0))-delta)
		if slot.charge<=0 and pressed: slot.quick_charge=slot.rhythm_remaining>0
		if slot.get("quick_charge",false): charge_time=float(slot.data.rhythm_charge)
	var power:=float(slot.data.damage)
	var cost:=0.0 if not special.is_empty() else float(row.get("ammoCost",0))
	var available:=float(slot.ammo)+int(slot.clips)*float(slot.capacity)
	if charge_time>0:
		var charging: bool=pressed and (slot.unlimited or available>=cost) and car.health>0 and slot.discharge<=0
		if charging:
			slot.charging_last_tick=true
			if slot.charge==0:
				loop_voice(arena,mount,id,id+"Charge",true)
			slot.charge=minf(charge_time,slot.charge+delta)
			charge_visual(mount,slot.charge/charge_time)
			return
		var bank=arena.voice_bank(mount,false)
		if bank: bank.loop(id+"Charge",null,mount,false,-6)
		charge_visual(mount,0)
		if car.health<=0:
			slot.charge=0
			slot.discharge=0
			return
		if id=="Laser":
			if slot.charge>0:
				slot.discharge=slot.charge
				spend(slot,cost*slot.charge)
				sound(arena,car,"LaserShot",car.global_position)
			slot.charge=0
			if slot.discharge<=0: return
			power*=slot.discharge
			slot.discharge=maxf(0,slot.discharge-delta)
			cost=0
		else:
			var ready: bool=slot.charge>=charge_time
			slot.charge=0
			if not ready:
				if slot.data.has("rhythm_window") and slot.get("charging_last_tick",false): slot.rhythm_remaining=0.0
				slot.charging_last_tick=false
				return
		pressed=true
	if id=="MiniGun":
		slot.charge=move_toward(float(slot.charge),float(row.charge)/30 if pressed else 0.0,delta)
		for barrel in mount.barrels: barrel.rotate_object_local(Vector3.FORWARD,slot.charge*delta*95)
		if slot.charge<float(row.charge)/30:
			loop_voice(arena,mount,id,id,false)
			return
	if id in AUTO_LOOPS:
		loop_voice(arena,mount,id,id,pressed and (slot.unlimited or available>=cost))
	if not pressed or slot.cooldown>0 or (not slot.unlimited and available<cost): return
	if slot.data.has("rhythm_window"):
		slot.rhythm_remaining=slot.data.rhythm_window
		slot.charging_last_tick=false
	if cost>0: spend(slot,cost)
	slot.cooldown=0.0 if guided else 1.0/maxf(0.01,float(slot.data.rof))
	if id=="Laser": slot.cooldown=1.0/30
	if id in ["FireTrail","Flamer"]: slot.cooldown=0.11
	slot.launched=true
	if is_instance_valid(mount.carried_missile): mount.carried_missile.hide()
	var index:=posmod(int(slot.cycle),mount.ports.size())
	slot.cycle+=1
	var port: Node3D=mount.ports[index]
	var origin:=port.global_position
	var direction:=-port.global_basis.z.normalized()
	if slot.channel=="primary": direction=arena.scoped_direction(car,origin,direction)
	if row.role=="Defensive": direction=car.global_basis.z.normalized()
	if id=="AutoGuns":
		# Each PanzerTruck gun follows its own target. Ordinary cars have one retrofit emitter.
		var fired:=false
		for i in mount.ports.size():
			var emitter: Node3D=mount.ports[i]
			var enemy=target(arena,car,emitter.global_position,100.0)
			var point: Vector3
			if enemy: point=enemy.global_position+Vector3.UP*0.7
			else:
				var closest:=100.0*100.0
				for prop in arena.props:
					if not is_instance_valid(prop) or not prop.is_visible_in_tree() or arena.props[prop].health<=0: continue
					var candidate: Vector3=prop.to_global(arena.props[prop].bounds.get_center())
					var d:=candidate.distance_squared_to(emitter.global_position)
					if d<closest:
						closest=d
						point=candidate
				if closest==100.0*100.0: continue
			var aim:=emitter.global_position.direction_to(point)
			if absf(aim.y)>0.995: continue
			if i<mount.gun_ports.size():
				var marker: Node3D=mount.gun_ports[i]
				marker.get_parent_node_3d().look_at(point)
				emitter.global_position=marker.global_position
				emitter.look_at(point)
			var length:=fire(arena,car,slot,i,emitter.global_position,aim,enemy,power,false,0)
			arena.weapon_observed.emit(car,slot.id,i,emitter.global_position,aim,length)
			fired=true
		if fired: sound(arena,car,id,origin)
		return
	if id=="DFA":
		var destination:=origin+direction*120
		var launch:=origin+direction*70+Vector3.UP*150
		var race=arena.get_parent()
		if race.get("states") is Array and race.get("cars") is Array and race.cars.has(car) and race.get("path") and (not player_owned or race.rank>1):
			var points: PackedVector3Array=race.path.points
			if points.size()>1:
				var station:int=clampi(int(race.states[(0 if not player_owned else race.cars.find(car))].loc.get("index",0)),0,points.size()-1)
				var offsets: Array=Parts.RULES.data.SpecialWeapons["DFA" if car.player_controlled else "AIDFA"].wayPointOffset
				launch=points[mini(station+int(offsets[0]),points.size()-1)]+Vector3.UP*150
				destination=points[mini(station+int(offsets[1]),points.size()-1)]
		origin=launch
		direction=origin.direction_to(destination)
	var count:=int(row.ammoCost) if id=="ShotGun" else int(row.get("amount",1))
	for i in count:
		var bore:=direction
		if count>1 or id in ["RearStriker","StrikerLauncher"]:
			var spread:=deg_to_rad(float(row.get("spread",7)))
			bore=bore.rotated(car.global_basis.x.normalized(),randf_range(-spread,spread)).rotated(Vector3.UP,randf_range(-spread,spread))
		var length:=fire(arena,car,slot,index,origin,bore,preferred,power,false,0)
		arena.weapon_observed.emit(car,slot.id,index,origin,bore,length)
	if id!="Laser" and id not in AUTO_LOOPS: sound(arena,car,id+"Shot" if id in ["RailGun","EnergyGun"] else id,origin)

static func charge_visual(mount, fraction: float) -> void:
	var mesh: MeshInstance3D=mount.charge_effect
	if mesh:
		mesh.visible=fraction>0
		mesh.scale=Vector3.ONE*maxf(0.01,fraction)


static func fire(arena, car, slot: Dictionary, index: int, origin: Vector3, direction: Vector3, preferred: Node3D, power: float, cosmetic: bool, remote_length: float) -> float:
	var id:=str(slot.data.br5)
	var row: Dictionary=Parts.RULES.data.Weapons[id]
	var mount=slot.assembly
	var projectile:=str(row.get("projectile",id))
	var spec: Dictionary=Parts.RULES.data.Projectiles.get(projectile,{})
	if row.has("turret"):
		Turret.new().deploy(arena,car,row.turret,origin,cosmetic)
	elif spec.get("script")=="BulletStreak" or id in ["RailGun","FlameThrower","Flamer","Laser","RoofTurretFlak"]:
		var reach:=100.0 if id=="RoofTurretFlak" else float(row.range)
		if id in ["Laser","RailGun"]: reach=5000
		if id in ["Flamer","FlameThrower"]: reach=16.0
		var distance:=remote_length if cosmetic else minf(150,reach)
		if not cosmetic:
			var visited: Array[RID]=[car.get_rid()]
			var query:=PhysicsRayQueryParameters3D.create(origin,origin+direction*reach)
			query.collide_with_areas=true
			query.collision_mask=0xffff
			# The railgun pierces each collider on the ray. Other guns stop at first contact.
			for n in (32 if id=="RailGun" else 1):
				query.exclude=visited
				var hit: Dictionary=arena.trace(origin,query.to,car) if n==0 else arena.get_world_3d().direct_space_state.intersect_ray(query)
				if hit.is_empty(): break
				distance=origin.distance_to(hit.position)
				arena.bullet_hit(hit,power,car,slot.data.get("mods",{}),direction)
				arena.particles.spark(hit.position)
				visited.append(hit.rid)
		if id=="RoofTurretFlak": Projectile.blast(arena,car,projectile,origin+direction*distance,cosmetic)
		var up:=Vector3.RIGHT if absf(direction.y)>0.99 else Vector3.UP
		var pose:=Transform3D(Basis.looking_at(direction,up),origin)
		if id in ["Laser","RailGun"]:
			var thickness:=clampf(power/maxf(float(slot.data.damage),0.01),0.15,1.0) if not cosmetic and id=="Laser" else 1.0
			Parts.beam(mount,pose,distance,thickness,0.065 if id=="Laser" else 0.22)
		elif id=="RoofTurretFlak":
			var streak: MeshInstance3D=mount.tracers[index]
			var old=streak.get_meta("fade") if streak.has_meta("fade") else null
			if old and old.is_valid(): old.kill()
			streak.global_transform=Transform3D(Basis.looking_at(-direction,up).scaled_local(Vector3(1,1,maxf(0.001,distance))),origin+direction*distance)
			streak.reset_physics_interpolation()
			streak.show()
			var fade:=streak.create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
			streak.set_meta("fade",fade)
			fade.tween_property(streak,"scale:z",0.001,0.1)
			fade.tween_callback(streak.hide)
		else:
			mount.tracer(index,pose,distance,0.07)
		mount.flash(index,0.065)
		if projectile.ends_with("Bullet"): arena.eject_shell(mount.ports[index],index)
		return distance
	elif id=="FireTrail":
		preload("res://race/br5hd/fire_tracks.gd").mark(arena,car,cosmetic)
	elif not spec.is_empty():
		mount.flash(index,0.07)
		Projectile.new().launch(arena,car,projectile,origin,direction,preferred,cosmetic)
	return 0.0
