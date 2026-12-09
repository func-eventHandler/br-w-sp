extends RefCounted

const HD := preload("res://race/br5hd/arsenal.gd")
const FINISH := preload("res://race/defense/weapon_finish.gdshader")
static var loops:Dictionary={}
const EnergyShot := preload("res://race/defense/energy_shot.gd")

static func fit(mount,id:String,data:Dictionary) -> void:
	var pivot:Node3D=mount.get_child(0)
	var body:Node3D=pivot.get_child(0)
	if data.has("shell"):
		body.free()
		body=load("res://race/defense/models/%s.glb"%data.shell).instantiate()
		pivot.add_child(body)
		var muzzle=body.find_child("*Fire*_Dummy",true,false)
		if muzzle: mount.ports[0].global_position=muzzle.global_position
		var parts:=body.find_children("*","MeshInstance3D",true,false)
		if body is MeshInstance3D: parts.append(body)
		for p in parts: p.material_override=HD.Parts.metal
	if id=="CD_Gatling" and not mount.barrels.is_empty():
		var first:MeshInstance3D=mount.barrels[0]
		var rotor:=MeshInstance3D.new()
		first.get_parent().add_child(rotor)
		rotor.transform=first.transform
		first.reparent(rotor)
		var black:=StandardMaterial3D.new()
		black.albedo_color=Color("#353739")
		black.metallic=.6
		for i in 3:
			var tube:MeshInstance3D=first if i==0 else MeshInstance3D.new()
			if i>0:
				tube.mesh=first.mesh
				rotor.add_child(tube)
			var angle:=TAU*i/3.0
			tube.position=Vector3(cos(angle)*.095,sin(angle)*.095,0)
			tube.scale=Vector3(.51,.51,1.0)
			tube.material_override=black
		mount.barrels.assign([rotor])
	if id in ["CD_Executioner","CD_Beam","CD_Zapper"]:
		var finish:=ShaderMaterial.new()
		finish.shader=FINISH
		finish.set_shader_parameter("atlas",HD.Parts.metal.albedo_texture)
		finish.set_shader_parameter("grey",id=="CD_Executioner")
		finish.set_shader_parameter("accent",Color(str(data.get("color","ffffff"))))
		var parts:=body.find_children("*","MeshInstance3D",true,false)
		if body is MeshInstance3D: parts.append(body)
		for p in parts:
			if p.material_override==HD.Parts.metal: p.material_override=finish

	if id in ["CD_Beam","CD_Zapper"]:
		var shot:=EnergyShot.new()
		shot.name="EnergyShot"
		mount.add_child(shot)
		shot.configure(id=="CD_Zapper",Color(str(data.color)))

static func sound_loop(arena,car,slot:Dictionary,active:bool) -> void:
	if not slot.data.has("loop") or slot.get("sounding",false)==active: return
	slot.sounding=active
	var key:String=slot.data.loop
	if active and not loops.has(key):
		var path:="res://race/br5hd/audio/%s.ogg"%key.trim_prefix("BR5_") if key.begins_with("BR5_") else "res://audio/sfx/%s.ogg"%key
		var stream:AudioStreamOggVorbis=load(path).duplicate()
		stream.loop=true
		loops[key]=stream
	var bank=arena.voice_bank(slot.assembly,active)
	if bank: bank.loop(key,loops.get(key),slot.assembly,active and GameAudio.effects_enabled,-6)
	if not active and slot.data.has("release"): arena.play_weapon_at(slot.data.release,car,car.global_position)

static func step(arena,car,slot:Dictionary,pressed:bool,dt:float) -> void:
	var spec:Dictionary=slot.data
	if slot.get("reload_left",0.0)>0:
		slot.reload_left=maxf(0,float(slot.reload_left)-dt)
		if slot.reload_left==0 and slot.clips>0:
			slot.clips-=1
			slot.ammo=slot.capacity
	var active:bool=pressed and car.health>0 and (slot.unlimited or slot.ammo>=1)
	if spec.has("spin"):
		slot.charge=move_toward(slot.charge,float(spec.spin) if active else 0.0,dt)
		for barrel in slot.assembly.barrels: barrel.rotate_object_local(Vector3.FORWARD,42*dt*slot.charge/float(spec.spin))
		active=active and slot.charge>=float(spec.spin)
	sound_loop(arena,car,slot,active)
	if not active or slot.cooldown>0: return
	slot.cooldown=1.0/float(spec.rof)
	if spec.has("reload"):
		if not slot.unlimited:
			slot.ammo-=1
			if slot.ammo<=0 and slot.clips>0: slot.reload_left=spec.reload
		car.velocity+=car.global_basis.z*3.8
	else: HD.spend(slot,1)
	var port:Node3D=slot.assembly.ports[0]
	var origin:=port.global_position
	var bore:Vector3=arena.scoped_direction(car,origin,-port.global_basis.z.normalized())
	if slot.id=="CD_Zapper":
		var nearest:=float(spec.range)
		for candidate in arena.rigs:
			if not is_instance_valid(candidate) or not candidate.has_meta("pursuit_id") or candidate.health<=0: continue
			var point:Vector3=candidate.global_position+Vector3.UP*.8
			var offset:=point-origin
			var distance:=offset.length()
			if distance>=nearest or offset.normalized().dot(-port.global_basis.z.normalized())<.48: continue
			var contact:Dictionary=arena.trace(origin,point,car)
			if not contact.is_empty() and arena.damage_owner(contact.collider)!=candidate: continue
			nearest=distance
			bore=offset.normalized()
	for pellet in int(spec.get("pellets",1)):
		var direction:=bore
		if spec.has("spread"):
			var spread:=deg_to_rad(float(spec.spread))
			direction=bore.rotated(car.global_basis.x,randf_range(-spread,spread)).rotated(Vector3.UP,randf_range(-spread,spread))
		var reach:=float(spec.range)
		var contact:Dictionary=arena.trace(origin,origin+direction*reach,car)
		var distance:=minf(reach,100.0 if slot.id=="CD_Gatling" else 140.0)
		if not contact.is_empty():
			distance=origin.distance_to(contact.position)
			arena.bullet_hit(contact,float(spec.damage),car,{},direction)
			arena.particles.spark(contact.position)
		present(arena,car,slot,origin,direction,distance,pellet==0)
		arena.weapon_observed.emit(car,slot.id,0,origin,direction,distance)

static func present(arena,car,slot:Dictionary,origin:Vector3,dir:Vector3,length:float,first:=true) -> void:
	var data:Dictionary=slot.data
	var mount=slot.assembly
	if slot.id=="CD_Gatling":
		# Use the BR4 MiniGun mount's flash, atlas-mapped Bullet mesh and casing.
		var life:=2.0/32.0 if not car.has_meta("remote_peer") else 0.085
		var up:=Vector3.RIGHT if absf(dir.y)>.99 else Vector3.UP
		mount.flash(0,life)
		mount.tracer(0,Transform3D(Basis.looking_at(dir,up),origin),length,life)
		arena.eject_shell(mount.ports[0],0)
		return
	if first:
		mount.flash(0,.075)
		if data.has("sounds"): arena.play_weapon_at(data.sounds.pick_random(),car,origin,slot.id)
	if slot.id in ["CD_Beam","CD_Zapper"]:
		mount.get_node("EnergyShot").fire(origin,dir,length)
	else:
		var up:=Vector3.RIGHT if absf(dir.y)>.99 else Vector3.UP
		mount.tracer(0,Transform3D(Basis.looking_at(dir,up),origin),length,.085)
