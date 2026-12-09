extends Node3D

signal weapon_observed(vehicle, id: String, port: int, origin: Vector3, direction: Vector3, distance: float)
signal peer_hit(vehicle, power: float, attacker, point: Vector3)
signal vehicle_destroyed_by(vehicle, attacker)
var pursuit
signal prop_destroyed(id: String, position: Vector3, attacker: Node)

const DefenseGuns := preload("res://race/defense/arsenal.gd")
const HDWeapons := preload("res://race/br5hd/arsenal.gd")
const Projectile = preload("res://race/ordnance.gd")
const Assembly = preload("res://race/weapon_mount.gd")
const PROP_LAYER := 1 << 14
var weapons: Dictionary = preload("res://race/data/weapons.json").data
var defaults: Dictionary = preload("res://race/data/loadouts.json").data
var mounts: Dictionary = preload("res://race/data/mounts.json").data
var destructibles: Dictionary = preload("res://race/data/destructibles.json").data
var rigs := {}
var props := {}
var orbital := preload("res://race/orbital/director.gd").new()
var observer
var world_sync
var weapon_material := preload("res://race/models/mounted_metal.tres")

const WeaponVoices := preload("res://race/weapon_audio.gd")
var voices: Array[AudioStreamPlayer3D] = []
var samples := {}
const Voice := preload("res://race/spatial_voice.gd")
const MAX_VOICES := 40
const HIT_VARIATIONS := {"metal":4,"concrete":2,"wood":3,"plastic":3,"default":6}
const Wreckage := preload("res://worlds/wreckage.gd")
var fx_material := StandardMaterial3D.new()
var modifiers := preload("res://race/weapon_modifiers.gd").new()
var particles = preload("res://race/blast.gd").new()


func _ready() -> void:
	add_child(orbital)
	add_child(particles)
	add_child(modifiers)
	fx_material.albedo_texture = preload("res://worlds/textures/Effects_Texture.png")
	fx_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fx_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fx_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	fx_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

func model(id: String):
	var path := "res://race/models/%s.obj" % id
	if not ResourceLoader.exists(path):
		return null
	var node := MeshInstance3D.new()
	node.mesh = load(path)
	node.material_override = fx_material if id in Assembly.Geometry.data.effects else weapon_material
	return node

func register_vehicle(vehicle, personality: String, loadout := {}) -> void:
	if loadout.has("reflectance") and vehicle.has_node("Visual"):
		vehicle.get_node("Visual").set_reflectance(float(loadout.reflectance))
	var base := personality
	for id: String in mounts:
		if personality.to_lower().begins_with(id.to_lower()):
			base = id
			break
	var kit: Dictionary = defaults.get(personality, defaults.get(base, defaults.Default)).duplicate()
	kit.merge(loadout, true)
	if rigs.has(vehicle):
		if is_instance_valid(orbital.feed) and orbital.feed.car==vehicle: orbital.cancel_targeting()
		leave_br5_view(vehicle)
		set_gun_sound(vehicle,"",false)
		for previous: Dictionary in rigs[vehicle]:
			if previous.assembly:
				previous.assembly.free()
	else:
		vehicle.tree_exiting.connect(func(): rigs.erase(vehicle), CONNECT_ONE_SHOT)
	var slots := []
	var keys := ["primary","secondary"]
	if kit.has("primary2"):
		keys.append_array(["primary2","primary3"])
	var rows := []
	var layout_rules := preload("res://race/mount_layout.gd")
	if kit.get("mount_layout") is Dictionary and layout_rules.normalized(kit.mount_layout)!=kit.mount_layout:
		layout_rules.store(kit,layout_rules.normalized(kit.mount_layout),kit.get("builtin_weapons",{}))
	if kit.get("mount_layout") is Dictionary:
		rows = preload("res://race/mount_layout.gd").slots(kit.mount_layout,kit.get("builtin_weapons",{}))
		if rows[0].id!=kit.get("primary","None") or rows[1].id!=kit.get("secondary","None"): rows.clear()
	if rows.is_empty():
		for key: String in keys:
			rows.append({"id":str(kit.get(key,"None")),"channel":key,"socket":""})
	if personality=="BR5_Scud" and not rows.any(func(r): return r.id in ["BR5_Redeemer","BR5_MobileRedeemer"]):
		if rows[1].id=="None": rows[1].id="BR5_MobileRedeemer"
		else: rows.append({"id":"BR5_MobileRedeemer","socket":"","channel":"secondary"})
	for row in rows:
		var slot: String = row.channel
		var id: String = row.id
		var data := preload("res://race/weapon_perks.gd").tune(weapons.get(id,{}),id,row.socket,kit.get("weapon_perks",[]))
		var special := preload("res://race/mount_layout.gd").special(id)
		var cap := 0 if special else int(data.get("ammo",0))
		var clips := int(kit.get(slot+"_clips",kit.get("primary_clips",0)))
		if special: clips = 0
		var assembly
		if not data.is_empty():
			assembly = Assembly.new()
			assembly.setup(self,vehicle,base,slot,str(data.get("base_model",id)),row.socket)
			if data.has("base_model"): DefenseGuns.fit(assembly,id,data)
			assembly.set_meta("audio_vehicle", vehicle)
		slots.append({"id":id,"channel":slot,"socket":row.socket,"data":data,"capacity":cap,"ammo":float(cap),"clips":clips,"max_clips":clips,
			"assembly":assembly,"cycle":0,"rearm":0.0,"cooldown":0.0,"charge":0.0,"discharge":0.0,"earned_unlimited":bool(kit.get("unlimited_"+slot,false)), "unlimited":bool(kit.get("unlimited_"+slot,false))})
	rigs[vehicle] = slots
	if vehicle.get("player_controlled")==true and is_instance_valid(vehicle.chase_camera):
		vehicle.chase_camera.primary_port=null
		for row in slots:
			if row.channel=="primary" and row.socket in ["","PrimaryWeapon1","SecondaryWeapon1","FrontWeapon2","TopWeapon1","TopWeapon2"] and is_instance_valid(row.assembly) and not row.assembly.ports.is_empty():
				vehicle.chase_camera.primary_port=row.assembly.ports[0]
				break

func refill(vehicle, ammo_pickup := false) -> void:
	for slot: Dictionary in rigs.get(vehicle, []):
		if ammo_pickup and vehicle.health>0 and slot.data.has("pickup_repair"):
			vehicle.health=minf(vehicle.max_health,vehicle.health+float(slot.data.pickup_repair))
		if preload("res://race/mount_layout.gd").special(slot.id): continue
		slot.ammo = float(slot.capacity)
		slot.clips = slot.max_clips
		if slot.get("rearm",0.0)>0 and slot.get("active",0)<=0:
			slot.rearm=0.0
			if vehicle.player_controlled and vehicle.health>0: GameAudio.sfx("SpecialReady")

func register_props(world_props: Dictionary) -> void:
	var local_bounds: Dictionary={}
	for id: String in world_props:
		for node in world_props[id]:
			if not is_instance_valid(node) or props.has(node):
				continue
			var options: Dictionary=node.get_meta("prop_options",{})
			var stats: Dictionary=destructibles.get(id,{})
			if stats.is_empty() and not options.has("health") and not options.has("material"): continue
			if not options.is_empty():
				stats={"indestructible":stats.is_empty() and not options.has("health"),"health":20,"impact_break":false,"material":"default","explosive":false,"death_effect":"Default","death_sound":""}.merged(stats,true).merged(options,true)
			if not local_bounds.has(id): local_bounds[id]=_prop_bounds(node)
			var bounds: AABB=_prop_bounds(node) if options.has("scale") else local_bounds[id]
			props[node] = {"id":id,"health":float(stats.health),"stats":stats,"bounds":bounds}
			if node is CollisionObject3D and not stats.impact_break:
				continue
			var area := Area3D.new()
			area.collision_layer = 0 if node is CollisionObject3D else PROP_LAYER
			area.collision_mask = 0xffff ^ PROP_LAYER
			area.monitoring = stats.impact_break
			area.set_meta("prop",node)
			var box := BoxShape3D.new()
			box.size = bounds.size.max(Vector3.ONE * 0.3)
			var shape := CollisionShape3D.new()
			shape.shape = box
			shape.position = bounds.get_center()
			area.add_child(shape)
			node.add_child(area)
			if stats.impact_break:
				area.body_entered.connect(_prop_impact.bind(node))

func _prop_bounds(node: Node3D) -> AABB:
	var meshes := node.find_children("*","MeshInstance3D",true,false)
	if node is MeshInstance3D:
		meshes.append(node)
	var bounds := AABB()
	for part: MeshInstance3D in meshes:
		if not part.mesh:
			continue
		var relative := node.global_transform.affine_inverse()*part.global_transform
		var box: AABB = relative*part.get_aabb()
		bounds = box if not bounds.has_volume() else bounds.merge(box)
	return bounds if bounds.has_volume() else AABB(Vector3(-0.6,0,-0.6),Vector3(1.2,1.6,1.2))

func _prop_impact(body: Node3D, prop: Node3D) -> void:
	if rigs.has(body) and absf(body.speed_mps) > 6:
		damage(prop, 1000, body)

func leave_br5_view(car) -> void:
	if car.has_meta("br5_guidance"): car.get_meta("br5_guidance").release_guidance()
	if car.has_meta("br5_gunner"):
		var view=car.get_meta("br5_gunner")
		view.cancel_requested=true
		view.stop()

func player_weapons(car, can_drive: bool, delta: float) -> void:
	for index in rigs.get(car,[]).size():
		var slot: Dictionary = rigs[car][index]
		if slot.channel not in ["primary","secondary"]: continue
		if car.has_meta("turret_yaw") and slot.channel=="primary": continue
		if slot.id.begins_with("AC130AutoGun") and slot.socket!="":
			var target: Node3D
			var distance := 250.0*250.0
			if can_drive:
				for other in rigs:
					if other==car or other.health<=0 or not other.is_visible_in_tree(): continue
					var d: float = car.global_position.distance_squared_to(other.global_position)
					if d<distance:
						distance=d
						target=other
			step_weapon(car,index,target!=null,delta,target)
		else:
			var action := "fire_primary" if slot.channel=="primary" else "fire_secondary"
			var trigger:=Input.is_action_pressed(action)
			if preload("res://race/mount_layout.gd").special(slot.id):
				trigger=Input.is_action_pressed("br5_special")
			elif car.has_meta("br5_gunner") or car.has_meta("br5_guidance"): trigger=false
			step_weapon(car,index,can_drive and trigger,delta)

func step_weapon(vehicle, index: int, pressed: bool, delta: float, target: Node3D = null) -> void:
	if not rigs.has(vehicle):
		return
	var slot: Dictionary = rigs[vehicle][index]
	var spec: Dictionary = slot.data
	if spec.is_empty():
		return
	if vehicle.get_meta("defense_intermission",false) and slot.id=="Gunship": return
	var remaining:=float(slot.get("rearm",0))
	if remaining>0.0:
		var rate:=1.0
		if float(slot.get("active",0))<=0 and vehicle.boost_seconds>0:
			rate=float(spec.get("nitro_recharge",1.0))
		slot.rearm=maxf(0.0,remaining-delta*rate)
		if slot.rearm==0 and vehicle.player_controlled and vehicle.health>0:
			GameAudio.sfx("SpecialReady")
	if spec.has("designation"):
		var just_pressed: bool=pressed and not slot.get("trigger_held",false)
		slot.trigger_held=pressed
		if vehicle.player_controlled and just_pressed and slot.rearm==0 and vehicle.health>0 and (Campaign.state.get("cheat_save",false) or vehicle.has_meta("core_defense_driver")):
			orbital.begin_targeting(vehicle,slot)
		return
	if vehicle.player_controlled:
		slot.unlimited = not vehicle.has_meta("core_defense_driver") and (vehicle.has_meta("turret_yaw") or Campaign.cheat("infinite_ammo", slot.earned_unlimited))
		if slot.unlimited and slot.ammo <= 0:
			slot.ammo = float(slot.capacity)
	var id: String = slot.id
	slot.cooldown = maxf(-delta,float(slot.cooldown)-delta)
	var mount = slot.assembly
	if vehicle.player_controlled and slot.channel=="primary" and (slot.socket in ["PrimaryWeapon1","SecondaryWeapon1","FrontWeapon2","TopWeapon1","TopWeapon2"] or (slot.socket=="" and index==0)):
		modifiers.aim(vehicle,mount,delta)
	if spec.has("base_model"):
		DefenseGuns.step(self,vehicle,slot,pressed,delta)
		return
	if spec.has("br5"):
		HDWeapons.step(self,vehicle,slot,pressed,delta,target)
		return
	var charge_limit:=int(spec.get("mods",{}).get("charge",0))
	if charge_limit>0 and slot.channel!="secondary" and id!="Laser":
		if vehicle.health<=0:
			slot["stored_rounds"]=0.0
			return
		if pressed and slot.ammo>0:
			slot["stored_rounds"]=minf(minf(charge_limit,slot.ammo),float(slot.get("stored_rounds",0))+delta*maxf(1.0,spec.rof))
			return
		var rounds:=mini(ceili(slot.get("stored_rounds",0)),floori(slot.ammo))
		slot["stored_rounds"]=0.0
		if rounds>0:
			_spend(slot,rounds)
			play_weapon_at("MachineGunSingleShot_SFX",vehicle,vehicle.global_position)
			for round_index in rounds: _hitscan(vehicle,slot,31.6 if id=="FlameThrower" else 1000.0,roll_damage(spec.damage))
		return
	if id in ["MiniGun","DualMiniGun"]:
		var speed := clampf(float(slot.charge),0.0,0.5)*32.0
		for barrel in mount.barrels:
			barrel.rotate_object_local(Vector3.FORWARD,deg_to_rad(speed)*delta*32.0)
	if target and (index>=2 or id.begins_with("AC130AutoGun")):
		var port: Node3D = mount.ports[0]
		# Director aims at the vehicle group center. Godot vehicle origins are at the keel/tires.
		var aim := target.global_position
		var collider := target.get_node_or_null("Collider") as CollisionShape3D
		if collider and collider.shape:
			if not collider.shape.has_meta("combat_center"):
				collider.shape.set_meta("combat_center",collider.shape.get_debug_mesh().get_aabb().get_center())
			aim = collider.to_global(collider.shape.get_meta("combat_center"))
		var direction := port.global_position.direction_to(aim)
		if direction.length_squared()>0.99:
			var up := Vector3.RIGHT if absf(direction.y)>0.999 else Vector3.UP
			port.global_basis = port.global_basis.orthonormalized().slerp(Basis.looking_at(direction,up),1.0-pow(0.95,32.0*delta))
	var sound_anchor: Node3D = mount
	var continuous: bool = slot.channel != "secondary"
	if continuous and (not pressed or vehicle.health<=0 or slot.ammo<=0) and id!="Laser":
		set_gun_sound(sound_anchor,id,false)
		mount.idle()
	if id == "Laser":
		_step_laser(vehicle,slot,pressed,delta)
		return
	if not pressed or vehicle.health <= 0 or slot.ammo <= 0:
		if spec.has("progressive"): slot.charge=0.0
		else: slot.charge = move_toward(float(slot.charge),0.0,delta*1.5)
		return
	slot.charge += delta
	if slot.charge < float(spec.get("chargeTime",0)) or slot.cooldown > 0:
		return
	if id == "FlameThrower":
		slot.cooldown = 1.0/32.0
		_spend(slot, float(spec.rof))
		set_gun_sound(sound_anchor,id,true)
		_hitscan(vehicle,slot,31.6,float(spec.damage))
	elif spec.has("progressive"):
		var factor:=lerpf(0.5,5.0,minf(float(slot.charge)/3.0,1.0))
		var interval:=1.0/(float(spec.rof)*factor)
		set_gun_sound(sound_anchor,id,true)
		while slot.cooldown<=0.0 and slot.ammo>0:
			slot.cooldown+=interval
			_spend(slot,1)
			_hitscan(vehicle,slot,1000.0,roll_damage(spec.damage))
	elif continuous:
		var dual := id.begins_with("Dual")
		var interval:=maxf(1.0,floorf(32.0/float(spec.rof)))/32.0
		if spec.has("tuned_rate"): interval=1.0/float(spec.rof)
		slot.cooldown=minf(0,float(slot.cooldown))+interval/(2.0 if dual else 1.0)
		_spend(slot,1)
		set_gun_sound(sound_anchor,id,true)
		_hitscan(vehicle,slot,1000.0,roll_damage(spec.damage))
	elif id == "NitroBoost":
		_spend(slot,1)
		slot.cooldown = 1.0 / float(spec.rof)
		vehicle.add_boost(slot.cooldown + 0.05)
		weapon_observed.emit(vehicle,id,0,vehicle.global_position,-vehicle.global_basis.z,0.0)
		play_weapon_at("NitroBoost_SFX",vehicle,vehicle.global_position)
	else:
		slot.cooldown = 1.0 / float(spec.rof)
		_spend(slot,5 if id=="GrenadeDeployer" else 1)
		var rear := id in ["MineDeployer","GrenadeDeployer"]
		var tip: int = slot.cycle % mount.ports.size()
		var muzzle: Node3D = mount.ports[tip]
		var direction := muzzle.global_basis.z.normalized() * (1 if rear else -1)
		var source := muzzle.global_position
		if vehicle.model_id in ["Tank","Autobot"] and id in ["MainGun","RocketPod"]:
			direction = elevated_direction(vehicle,source,direction,target)
		mount.flash(tip,0.10)
		slot.cycle += 1
		if id=="GrenadeDeployer":
			var burst := muzzle.create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
			for i in 5:
				burst.tween_interval(2.0/32.0)
				burst.tween_callback(_drop_grenade.bind(vehicle,muzzle,spec))
		else:
			Projectile.new().launch(self,vehicle,id,spec,source,direction)
		match id:
			"RocketPod","AirstrikeLauncher": play_weapon_at("RocketPodLaunch_SFX",vehicle,source)
			"MainGun": play_weapon_at("MainGun%d_SFX" % randi_range(1,2),vehicle,source,"MainGun")
			"GrenadeLauncher": play_weapon_at("GrenadeLauncher%d_SFX" % randi_range(1,3),vehicle,source,"GrenadeLauncher")

# Only adjust elevation. Steering or turret rotation still owns the azimuth.
func elevated_direction(car: Node3D, origin: Vector3, bore: Vector3, preferred: Node3D) -> Vector3:
	var flat := bore.slide(Vector3.UP).normalized()
	if flat.is_zero_approx(): flat = -car.global_basis.z.slide(Vector3.UP).normalized()
	var best := INF
	var point := origin + flat*85.0
	point.y = car.global_position.y + 0.75
	for other in ([preferred] if preferred else rigs.keys()):
		if not is_instance_valid(other) or other == car or other.health <= 0 or not other.is_visible_in_tree(): continue
		var shape := other.get_node_or_null("Collider") as CollisionShape3D
		var center: Vector3 = other.global_position+Vector3.UP
		if shape and shape.shape:
			if not shape.shape.has_meta("combat_center"):
				shape.shape.set_meta("combat_center",shape.shape.get_debug_mesh().get_aabb().get_center())
			center=shape.to_global(shape.shape.get_meta("combat_center"))
		var offset := center-origin
		var forward := offset.dot(flat)
		if forward<=1.0 or forward>360.0: continue
		var off_axis := absf(offset.dot(flat.cross(Vector3.UP)))
		if off_axis>2.5+forward*(0.21 if preferred else 0.07): continue
		var score := off_axis/forward + forward*0.00005
		if score<best:
			best=score
			point=center
	var delta := point-origin
	return (flat*maxf(1.0,delta.dot(flat))+Vector3.UP*delta.y).normalized()

func _drop_grenade(vehicle, muzzle: Node3D, spec: Dictionary) -> void:
	if not is_instance_valid(vehicle) or vehicle.health<=0:
		return
	Projectile.new().launch(self,vehicle,"GrenadeDeployer",spec,muzzle.global_position,muzzle.global_basis.z.normalized())
	play_weapon_at("Grenade%d_SFX" % randi_range(1,5),vehicle,muzzle.global_position,"GrenadeDeployer")

func _step_laser(vehicle, slot: Dictionary, pressed: bool, delta: float) -> void:
	var mount = slot.assembly
	if vehicle.health<=0:
		stop_charge(slot)
		mount.laser_visual(0.0,0.0)
		set_gun_sound(mount,"Laser",false)
		return
	var charge_limit:=180.0 if slot.data.has("overcharge") else 60.0
	if pressed and slot.discharge<=0 and slot.charge<charge_limit and slot.ammo>0:
		if slot.charge<=0:
			play_charge(mount)
		var ticks:=minf(delta*32,charge_limit-float(slot.charge))
		if not slot.unlimited: ticks=minf(ticks,(slot.ammo+slot.clips*slot.capacity)/float(slot.data.rof))
		slot.charge+=ticks
		slot.afterglow=0.0
		_spend(slot,ticks*float(slot.data.rof))
		mount.laser_visual(slot.charge/60.0,0)
		return
	stop_charge(slot)
	if slot.discharge<=0 and slot.charge>0:
		slot.beam_power=maxf(1.0,slot.charge/60.0)
		slot.afterglow=(slot.beam_power-1.0)*0.4
		slot.discharge=15.0*minf(1,slot.charge/60.0)
		slot.charge=0.0
	if slot.discharge<=0:
		slot.afterglow=maxf(0,float(slot.get("afterglow",0))-delta)
		mount.laser_visual(float(slot.afterglow)*0.3,float(slot.get("beam_length",0)))
		set_gun_sound(mount,"Laser",false)
		return
	slot.discharge=maxf(0.0,slot.discharge-16.0*delta)
	var port: Node3D=mount.ports[0]
	var origin:=port.global_position
	var hit:=trace(origin,origin-port.global_basis.z.normalized()*750.0,vehicle)
	var distance:=750.0
	if not hit.is_empty():
		distance=origin.distance_to(hit.position)
		if slot.cooldown<=0:
			bullet_hit(hit,slot.discharge*slot.beam_power,vehicle,slot.data.get("mods",{}),-port.global_basis.z)
			particles.spark(hit.position)
			slot.cooldown=1.0/32.0
	if slot.get("net_laser_wait",0.0)<=0:
		weapon_observed.emit(vehicle,"Laser",0,origin,-port.global_basis.z,distance)
		slot.net_laser_wait=0.08
	slot.net_laser_wait -= delta
	slot.beam_length=distance
	mount.laser_visual(maxf(float(slot.afterglow)*0.3,slot.discharge*slot.beam_power/15.0),distance)
	set_gun_sound(mount,"Laser",slot.discharge>0)

func play_charge(mount, elapsed := 0.0) -> void:
	var sample:=preload("res://audio/sfx/LaserCharge_SFX.ogg")
	if elapsed>=sample.get_length(): return
	voice_bank(mount).loop("LaserCharge",sample,mount,true,-6,elapsed)

func stop_charge(slot: Dictionary) -> void:
	var mount = slot.assembly
	if is_instance_valid(mount):
		var bank = voice_bank(mount,false)
		if bank: bank.loop("LaserCharge",null,mount,false,-6)

func voice_bank(source: Node, create := true):
	var car: Node=source.get_meta("audio_vehicle") if source.has_meta("audio_vehicle") else source
	var bank=car.get_node_or_null("WeaponVoices")
	if not bank and create:
		bank=WeaponVoices.new()
		bank.name="WeaponVoices"
		car.add_child(bank)
	return bank

func play_weapon_at(id: String, car: Node3D, at: Vector3, family := "") -> void:
	if voice_bank(car).new_shot(id if family=="" else family):
		play_at(id,at,-6,20,200,car)

func _spend(slot: Dictionary, amount: float) -> void:
	if slot.unlimited:
		return
	slot.ammo = float(slot.ammo) - amount
	if slot.ammo <= 0 and slot.clips > 0:
		slot.ammo += slot.capacity
		slot.clips -= 1
	slot.ammo = maxf(slot.ammo,0)

func scoped_direction(car, origin: Vector3, bore: Vector3) -> Vector3:
	if not car.get_meta("defense_scoped",false) or not is_instance_valid(car.chase_camera): return bore
	var cam:Camera3D=car.chase_camera
	var start:=cam.global_position
	var end:=start-cam.global_basis.z*500.0
	var contact:=trace(start,end,car)
	var point:Vector3=contact.get("position",end)
	return origin.direction_to(point) if (point-origin).dot(bore)>0 else bore

func _hitscan(vehicle, slot: Dictionary, reach: float, power: float) -> void:
	var mount = slot.assembly
	var index: int = slot.cycle % mount.ports.size()
	slot.cycle += 1
	var port: Node3D = mount.ports[index]
	var pose := port.global_transform.orthonormalized()
	var origin := pose.origin
	var direction := scoped_direction(vehicle,origin,-pose.basis.z)
	pose.basis=Basis.looking_at(direction,Vector3.RIGHT if absf(direction.y)>.99 else Vector3.UP)
	var hit := trace(origin,origin+direction*reach,vehicle)
	var distance := minf(reach,100.0) if slot.id != "Laser" else reach
	if not hit.is_empty():
		distance = origin.distance_to(hit.position)
		var mods:Dictionary=slot.data.get("mods",{})
		bullet_hit(hit,power,vehicle,mods,direction)
		var remaining:=reach-distance
		var reflected:=direction
		for bounce in clampi(int(mods.get("ricochets",0)),0,8):
			if hit.is_empty() or remaining<=0.05: break
			reflected=reflected.bounce(hit.normal).normalized()
			var start: Vector3=hit.position+reflected*0.04
			hit=trace(start,start+reflected*remaining,vehicle)
			var length:=minf(100,remaining) if hit.is_empty() else start.distance_to(hit.position)
			var line=model("Bullet")
			if line:
				add_child(line)
				var up:=Vector3.UP if absf(reflected.y)<0.99 else Vector3.RIGHT
				Assembly.draw_tracer(line,Transform3D(Basis.looking_at(reflected,up),start),length,0.08,false)
				line.create_tween().tween_interval(0.12).finished.connect(line.queue_free)
			if not hit.is_empty(): bullet_hit(hit,power,vehicle,mods,reflected)
			remaining-=length
	var id: String = slot.id
	var lifetime := minf(0.14,maxf(0.04,float(slot.cooldown)*mount.ports.size()))
	mount.flash(index,lifetime)
	weapon_observed.emit(vehicle,id,index,origin,direction,distance)
	if not hit.is_empty() and id!="FlameThrower":
		particles.spark(hit.position)
	mount.tracer(index,pose,distance,lifetime)
	if id in ["MachineGun","DualMachineGun","MiniGun","DualMiniGun"]:
		eject_shell(port,index)

func eject_shell(port: Node3D, index: int) -> void:
	var shell:=Sprite3D.new()
	shell.texture=preload("res://race/art/PartShell1.png") if index==0 else preload("res://race/art/PartShell2.png")
	shell.billboard=BaseMaterial3D.BILLBOARD_ENABLED
	shell.pixel_size=0.11/shell.texture.get_width()
	add_child(shell)
	var start:=port.global_position+port.global_basis.z*0.6
	shell.global_position=start
	var direction:=port.global_basis.x*(1.0 if index==0 else -1.0)
	var initial: Vector3=direction*randf_range(2,6)+Vector3.UP*1.7
	var tween:=shell.create_tween()
	tween.tween_method(func(t:float):shell.global_position=start+initial*t+Vector3.DOWN*5*t*t,0.0,1.5,1.5)
	tween.tween_callback(shell.queue_free)

func trace(origin: Vector3, end: Vector3, vehicle, extra_exclude: CollisionObject3D = null) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(origin,end)
	query.collide_with_areas = true
	var ignored: Array[RID] = []
	if extra_exclude: ignored.append(extra_exclude.get_rid())
	if vehicle is CollisionObject3D:
		ignored.append(vehicle.get_rid())
		var displaced := vehicle.get_node_or_null("DisplacedTraffic") as CollisionObject3D
		if displaced:
			ignored.append(displaced.get_rid())
	query.exclude = ignored
	return get_world_3d().direct_space_state.intersect_ray(query)

## Police and defense turrets have FBX muzzle nodes, rather than equippable weapon slots.
func mounted_shot(shooter: Node3D, muzzle: Node3D, direction: Vector3, power: float, reach := 100.0) -> void:
	if direction.is_zero_approx():
		return
	eject_shell(muzzle,0)
	var origin := muzzle.global_position
	var forward := direction.normalized()
	var hit := trace(origin,origin+forward*reach,shooter)
	var distance := minf(reach,100.0)
	if not hit.is_empty():
		distance = origin.distance_to(hit.position)
		bullet_hit(hit,power,shooter)
		particles.spark(hit.position)
	var tracer := muzzle.get_node_or_null("ShotTracer") as MeshInstance3D
	if not tracer:
		tracer = model("Bullet")
		tracer.name = "ShotTracer"
		muzzle.add_child(tracer)
		tracer.top_level = true
	var up := Vector3.RIGHT if absf(forward.y)>0.999 else Vector3.UP
	var pose := Transform3D(Basis.looking_at(forward,up),origin)
	Assembly.draw_tracer(tracer,pose,distance,3.0/32.0,false,0.2)
	play_at("MachineGunSingleShot_SFX",origin,-8,20,200,shooter)

func bullet_hit(hit: Dictionary, power: float, shooter: Node3D, mods: Dictionary = {}, direction := Vector3.ZERO) -> void:
	if mods.has("redline_damage") and shooter.health>0 and shooter.health<shooter.max_health/3.0:
		power*=float(mods.redline_damage)
	var surface := "default"
	var proxy := false
	var node: Node = hit.collider
	while is_instance_valid(node):
		if node.has_meta("support_flight"):
			surface="metal"
			break
		if node.has_method("take_damage"):
			proxy = not (node.get("spec") is Dictionary and node.spec.get("family")=="Traffic")
			surface = "metal"
			break
		if node.has_meta("prop"):
			node = node.get_meta("prop")
		if props.has(node):
			surface = str(props[node].stats.get("material","default"))
			break
		node = node.get_parent()
	var kind := surface if HIT_VARIATIONS.has(surface) else "default"
	var sample := "Hit%s%d_SFX" % [kind.capitalize(),randi_range(1,HIT_VARIATIONS[kind])]
	# The release references HitPlastic1-3, but ships none of those samples.
	if kind=="plastic" and not ResourceLoader.exists("res://audio/sfx/"+sample+".ogg"):
		sample = "HitDefault%d_SFX" % randi_range(1,6)
	play_at(sample,hit.position,-10)
	if proxy and randi_range(1,3)==1:
		play_at("HitGlass%d_SFX" % randi_range(1,3),hit.position,-10)
	if not mods.is_empty(): modifiers.hit(hit.collider,hit.position,direction,shooter,mods)
	damage(hit.collider,power,shooter,hit.position)
	if mods.get("blast",false): explode(hit.position,{"outer_radius":4.0,"inner_radius":1.0,"blast_damage":power},shooter)

# Resolve compound hit areas once so a prop with several shapes takes one round.
func damage_owner(node: Node) -> Node:
	while is_instance_valid(node):
		if node.has_meta("prop"): node = node.get_meta("prop")
		if rigs.has(node) or props.has(node) or node.has_method("take_damage") or node.has_meta("support_flight"): return node
		node = node.get_parent()
	return null

func impact_splash(hit: Dictionary, power: float, shooter: Node3D, radius: float) -> void:
	var shape := SphereShape3D.new()
	shape.radius = radius
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform = Transform3D(Basis.IDENTITY,hit.position)
	query.collide_with_areas = true
	var victims := {}
	for contact in get_world_3d().direct_space_state.intersect_shape(query,32) + [hit]:
		var victim := damage_owner(contact.collider)
		if victim==shooter and shooter.get("player_controlled")!=true: continue
		if victim and not victims.has(victim):
			victims[victim] = true
			damage(victim,power,shooter,hit.position)

func damage(target, amount: float, attacker, at = null) -> void:
	var node = target
	while is_instance_valid(node):
		if node.has_meta("defense_director") and node.get_meta("defense_director").intercept(node,amount,attacker): return
		if node.has_meta("pursuit_prop"):
			if node.is_queued_for_deletion(): return
			if is_instance_valid(attacker) and (attacker.has_meta("pursuit_id") or attacker.has_meta("pursuit_turret")): return
		if node.has_meta("practice_unit"):
			if node.get_meta("practice_unit").intercept(node,amount,attacker): return
		elif node.has_meta("pursuit_id") and pursuit and pursuit.intercept_hit(node,amount,attacker): return
		if node.has_meta("support_flight"):
			node.get_meta("support_flight").hit(amount,attacker)
			return
		if node.has_meta("convoy"):
			if observer and attacker==observer.local_car(): node.get_meta("convoy").report("truck",{"n":amount})
			return
		if node.has_meta("remote_peer"):
			peer_hit.emit(node,amount,attacker,node.global_position if at==null else at)
			return
		if rigs.has(node) or (node.has_method("take_damage") and not props.has(node)):
			if is_instance_valid(attacker) and attacker.has_meta("convoy") and observer and node==observer.local_car():
				if attacker.get_meta("convoy").state.team.get(observer.online.local_id)==0: return
			if observer and node==observer.local_car() and observer.is_npc(attacker):
				if observer.protected_driver() or observer.authority_id()!=observer.online.local_id: return
			if world_sync and node.has_meta("traffic_slot") and world_sync.intercept_damage(node,amount,attacker,at):
				return
			var before:=float(node.health)
			if pursuit and node.has_meta("traffic_slot") and is_instance_valid(attacker): node.set_meta("pursuit_attacker",attacker)
			node.take_damage(amount)
			if node.has_meta("pursuit_attacker"): node.remove_meta("pursuit_attacker")
			if before>0 and node.health<=0: vehicle_destroyed_by.emit(node,attacker)
			if before>0 and node.health<=0 and node.has_meta("traffic_slot") and observer and observer.hub:
				var mg=observer.game.minigames
				if mg and mg.host==observer.online.local_id and mg.state.get("mode")=="juggernaut" and mg.state.phase=="live" and attacker==mg.driver(mg.state.role): mg.state.cash+=3000
			modifiers.counter(attacker,node.global_position if at==null else at,before-float(node.health))
			return
		if node.has_meta("prop"):
			node = node.get_meta("prop")
		if props.has(node):
			if world_sync and world_sync.intercept_damage(node,amount,attacker,at):
				return
			var state: Dictionary = props[node]
			if state.stats.get("indestructible",false): return
			modifiers.counter(attacker,node.global_position if at==null else at,minf(amount,state.health))
			state.health -= amount
			if state.health <= 0:
				var pos: Vector3 = node.global_position
				props.erase(node)
				if node.has_meta("pursuit_turret"): node.take_damage(node.health)
				else: Wreckage.spawn(self,pos,state.id,node)
				node.hide()
				node.queue_free()
				prop_destroyed.emit(state.id,pos,attacker)
				var death_sound: String = state.stats.get("death_sound","")
				if not death_sound.is_empty():
					play_at(death_sound,pos,-5.0)
				if state.stats.explosive:
					var radius: float=state.bounds.size.length()*0.5
					prop_explosion.call_deferred(pos,attacker,state.stats.death_effect,radius,2.0 if node.get_meta("electric_blast",false) else 1.0,state.stats,world_sync!=null and not world_sync.is_master() and node.has_meta("pursuit_prop"))
			return
		node = node.get_parent()

## [PS] Explosion DestroyObject selects sound family and audible range by model radius.
func prop_explosion(pos: Vector3, attacker, effect_id: String, radius: float, multiplier := 1.0, overrides := {}, visual_only := false) -> void:
	var blasts: Dictionary = preload("res://race/data/blasts.json").data
	var spec: Dictionary = blasts.get(effect_id,blasts.Default).duplicate()
	if overrides.has("explosion_radius"):
		spec.inner_radius=minf(float(spec.inner_radius),overrides.explosion_radius)
		spec.outer_radius=overrides.explosion_radius
	if overrides.has("explosion_damage"): spec.blast_damage=overrides.explosion_damage
	spec["visual_multiplier"]=multiplier
	for key in ["outer_radius","inner_radius","blast_damage"]: spec[key]=float(spec[key])*multiplier
	var size_name := "Small" if radius<=2.0 else ("Medium" if radius<=5.0 else "Large")
	var distance_factor := 1.0 if radius<=2.0 else (3.0 if radius<=5.0 else 7.0)
	play_at("Explosion%s_SFX" % size_name,pos,-4,20*distance_factor,200*distance_factor)
	if visual_only: show_explosion(pos,float(spec.outer_radius)/multiplier,"",multiplier)
	else: explode(pos,spec,attacker,"")

func roll_damage(value) -> float:
	return randf_range(value[0],value[1]) if value is Array else float(value)

func echo_blast(at: Vector3, spec: Dictionary, owner_ref: WeakRef, sound_name: String, cosmetic: bool) -> void:
	var attacker=owner_ref.get_ref()
	if cosmetic or not is_instance_valid(attacker): show_explosion(at,spec.outer_radius,sound_name)
	else: explode(at,spec,attacker,sound_name)

func explode(pos: Vector3, spec: Dictionary, attacker, sound_name := "GrenadeExplosion_SFX") -> void:
	var visual_multiplier:=float(spec.get("visual_multiplier",1.0))
	show_explosion(pos,maxf(3.5,float(spec.outer_radius)/visual_multiplier),sound_name,visual_multiplier)
	for flight in orbital.flights:
		if not flight.impacted: apply_blast(flight.hull,pos,spec,attacker)
	for car in rigs.keys():
		if is_instance_valid(car):
			apply_blast(car,pos,spec,attacker)
	for prop in props.keys():
		if is_instance_valid(prop):
			apply_blast(prop,pos,spec,attacker)

func apply_blast(target, pos: Vector3, spec: Dictionary, attacker) -> void:
	if target==spec.get("exclude_wreck"): return
	var nearest: Vector3 = target.global_position
	if target==attacker and spec.get("designation","")=="Bomber" and target.get("player_controlled")!=true: return
	if props.has(target):
		var box: AABB = props[target].bounds
		nearest = target.to_global(target.to_local(pos).clamp(box.position,box.end))
	var distance := pos.distance_to(nearest)
	if distance > float(spec.outer_radius):
		return
	var falloff := 1.0
	if float(spec.outer_radius)>float(spec.inner_radius): falloff-=clampf(inverse_lerp(float(spec.inner_radius),float(spec.outer_radius),distance),0.0,1.0)
	damage(target,float(spec.blast_damage)*falloff,attacker,nearest)

func detonate(pos: Vector3, attacker) -> void:
	# The Director effect is limited to the current track tile (250 units wide).
	for node in props.keys():
		if is_instance_valid(node) and pos.distance_squared_to(node.global_position) < 125.0*125.0:
			damage(node,10000,attacker)

func show_explosion(pos: Vector3, diameter: float, sound_name := "ExplosionLarge_SFX", visual_multiplier := 1.0) -> void:
	particles.burst(pos,diameter,0.5,null,visual_multiplier)
	if not sound_name.is_empty():
		play_at(sound_name,pos,-4)

func set_gun_sound(source, id: String, playing: bool) -> void:
	var bank=voice_bank(source,playing)
	if not bank: return
	if id.is_empty():
		bank.silence()
		return
	var sample := "MachineGun" if "MachineGun" in id else "MiniGun"
	if id=="Laser": sample="Laser"
	if id=="FlameThrower": sample="FlameThrower2"
	var path := "res://audio/sfx/%s_SFX.ogg" % sample
	var audio=get_node_or_null("/root/GameAudio")
	var active: bool=playing and (not audio or audio.effects_enabled)
	bank.loop(sample,load(path) if active else null,source,active,-4)

## Director surround sounds use the player's camera and [20, 200] near/far distances.
func play_at(id: String, position_3d: Vector3, gain := -6.0, near_range := 20.0, far_range := 200.0, moving_anchor: Node3D=null) -> void:
	var audio = get_node_or_null("/root/GameAudio")
	if audio and not audio.effects_enabled:
		return
	var camera := get_viewport().get_camera_3d()
	if camera and position_3d.distance_squared_to(camera.global_position) >= far_range*far_range:
		return
	if not samples.has(id):
		var path := "res://race/br5hd/audio/%s.ogg" % id.trim_prefix("BR5_") if id.begins_with("BR5_") else "res://audio/sfx/%s.ogg" % id
		samples[id] = load(path) if ResourceLoader.exists(path) else null
	if not samples[id]:
		return
	var voice: AudioStreamPlayer3D
	for candidate in voices:
		if not candidate.playing:
			voice = candidate
			break
	if not voice:
		if voices.size() >= MAX_VOICES:
			return
		voice = Voice.new()
		voice.bus = &"Effects"
		add_child(voice)
		voices.append(voice)
	voice.start(samples[id],position_3d,gain,near_range,far_range,moving_anchor)
