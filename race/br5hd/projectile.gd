extends Node3D

const Parts := preload("res://race/br5hd/parts.gd")
const Trail := preload("res://race/projectile_trail.gd")
var arena
var shooter
var id: String
var spec: Dictionary
var cosmetic: bool
var lifetime: float
var motion: Vector3
var locked_target: Node3D
var stuck_to: Node3D
var stuck_at: Vector3
var settled := false
var finished := false
var elapsed := 0.0
var pulse := 0.0
var thrust := 0.0
var trail
const DFA_AFTERBURNER_MULTIPLIER := 7.0
const Feed := preload("res://race/br5hd/missile_feed.gd")
const GUIDED := ["DFA","Redeemer","MobileRedeemer"]
var feed
var hull_layers := {}
var boosted := false
var replication_id := 0
var replicated := false
var net_position := Vector3.ZERO
var net_age := 0.0
var mouse_look := Vector2.ZERO
var previous_mouse := Input.MOUSE_MODE_VISIBLE
const Pointer := preload("res://vehicles/captured_pointer.gd")

func launch(manager, car, weapon: String, origin: Vector3, direction: Vector3, preferred: Node3D, only_visual: bool, network_replica := false) -> void:
	arena=manager
	shooter=car
	id=weapon
	cosmetic=only_visual
	replicated=network_replica
	spec=Parts.RULES.data.Projectiles.get(id,{"prefab":"Flame1","lifeTime":2.5,"speed":0,"damage":5})
	lifetime=float(spec.lifeTime)
	motion=direction*float(spec.speed)
	locked_target=preferred
	arena.add_child(self)
	global_position=origin
	var body:Node3D
	if id in ["MobileRedeemer","Redeemer"] and car.vehicle_id=="BR5_Scud":
		for row in arena.rigs.get(car,[]):
			if not is_instance_valid(row.assembly) or not is_instance_valid(row.assembly.carried_missile): continue
			var source:MeshInstance3D=row.assembly.carried_missile
			var shell:=MeshInstance3D.new()
			shell.mesh=source.mesh
			shell.scale=source.global_basis.get_scale().abs()
			shell.material_override=source.material_override
			for i in source.get_surface_override_material_count(): shell.set_surface_override_material(i,source.get_surface_override_material(i))
			body=shell
			break
	if not body: body=Parts.model(str(spec.prefab))
	if body:
		add_child(body)
		if id=="FireTrail":
			var mat:=StandardMaterial3D.new()
			mat.albedo_texture=load("res://race/br5hd/textures/Flames_Texture.png")
			mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.blend_mode=BaseMaterial3D.BLEND_MODE_ADD
			mat.cull_mode=BaseMaterial3D.CULL_DISABLED
			var surfaces:=body.find_children("*","MeshInstance3D",true,false)
			if body is MeshInstance3D: surfaces.append(body)
			for mesh in surfaces: mesh.material_override=mat
			body.scale=Vector3.ONE*2.7
	if id in ["Mine","FireTrail"]:
		var road: Dictionary=arena.trace(origin+Vector3.UP*0.5,origin+Vector3.DOWN*45,shooter)
		if not road.is_empty(): global_position=road.position+road.normal*0.09
		settled=true
	elif id in ["Barrel","Caltrop"]:
		motion=direction*randf_range(3,8)+Vector3.UP*4+car.global_basis.x*randf_range(-4,4)
	elif id=="Striker":
		motion=(direction+Vector3.UP*randf_range(0.17,0.34)).normalized()*spec.speed
	if not replicated and id in ["HomingMissile","Missile","DFA","Redeemer","MobileRedeemer"] and not is_instance_valid(locked_target):
		locked_target=nearest(float(car.spec.get("maxspeed",60))*6,direction)
	if id in GUIDED or "Rocket" in id or "Missile" in id or id=="Striker":
		add_to_group("flight_hud_missiles")
		set_meta("flight_source",weakref(car))
		if is_instance_valid(locked_target) and id in ["HomingMissile","Redeemer","MobileRedeemer"]: set_meta("flight_seeker",weakref(locked_target))
	if spec.get("trail","None")!="None":
		trail=Trail.new()
		if id in GUIDED: trail.layers=1 << (Feed.HULL_LAYER-1)
		arena.add_child(trail)
		trail.advance(origin,1)
	orient()
	reset_physics_interpolation()
	if id in GUIDED and not cosmetic and car.player_controlled:
		if car.has_meta("br5_guidance"): car.get_meta("br5_guidance").release_guidance()
		if car.has_meta("br5_gunner"): car.get_meta("br5_gunner").stop()
		car.set_meta("br5_guidance",self)
		previous_mouse=Input.mouse_mode
		if car.chase_camera: car.chase_camera.release_aim_pointer(true)
		Input.mouse_mode=Input.MOUSE_MODE_CAPTURED
		if body:
			var geometry:=body.find_children("*","GeometryInstance3D",true,false)
			if body is GeometryInstance3D: geometry.append(body)
			for mesh in geometry:
				hull_layers[mesh]=mesh.layers
				mesh.layers=1 << (Feed.HULL_LAYER-1)
		feed=Feed.new()
		feed.capture_lost.connect(release_guidance)
		feed.open(self,id,0.5)
		if is_instance_valid(arena.observer):
			replication_id=arena.observer.guided.track(self)
	set_process_input(feed!=null)

func _input(event: InputEvent) -> void:
	if not feed: return
	if id=="DFA" and event.is_action_pressed("br5_special"):
		# Weapon mounts poll Input during physics even after the viewport consumes V.
		# Give this press to the missile so a rearmed mount waits for the next press.
		for slot in arena.rigs.get(shooter,[]):
			if preload("res://race/mount_layout.gd").special(slot.id):
				slot.held=true
				slot.trigger_held=true
		boosted=true
		locked_target=null
		motion=motion.normalized()*float(spec.speed)*DFA_AFTERBURNER_MULTIPLIER
		preload("res://race/br5hd/dfa_stage.gd").separate(self,arena)
		release_guidance(true)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("pause"):
		release_guidance()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and Input.mouse_mode==Input.MOUSE_MODE_CAPTURED:
		mouse_look+=Pointer.movement(event,get_viewport(),true)
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode!=Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode=Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()

func release_guidance(stage_ejected := false) -> void:
	if not is_instance_valid(feed): return
	feed.end_feed(stage_ejected)
	feed=null
	if Input.mouse_mode==Input.MOUSE_MODE_CAPTURED: Input.mouse_mode=previous_mouse
	if is_instance_valid(shooter) and shooter.has_meta("br5_guidance") and shooter.get_meta("br5_guidance")==self:
		shooter.remove_meta("br5_guidance")
	for mesh in hull_layers:
		if is_instance_valid(mesh): mesh.layers=hull_layers[mesh]
	hull_layers.clear()
	set_process_input(false)

func apply_flight(position_sample: Vector3, velocity_sample: Vector3) -> void:
	if id=="DFA" and not boosted and velocity_sample.length()>float(spec.speed)*1.5:
		boosted=true
		preload("res://race/br5hd/dfa_stage.gd").separate(self,arena)
	net_position=position_sample
	motion=velocity_sample
	net_age=0.0
	orient()

func nearest(reach: float, forward := Vector3.ZERO) -> Node3D:
	var best:=reach*reach
	var enemy: Node3D
	for car in arena.rigs:
		if not is_instance_valid(car) or car==shooter or not car.visible or car.health<=0: continue
		var offset: Vector3=car.global_position-global_position
		if offset.length_squared()<best and (forward.is_zero_approx() or forward.dot(offset.normalized())>0.15):
			enemy=car
			best=offset.length_squared()
	return enemy

func orient() -> void:
	if motion.length_squared()>0.01:
		var dir:=motion.normalized()
		global_basis=Basis.looking_at(dir,Vector3.RIGHT if absf(dir.y)>0.995 else Vector3.UP)

func _physics_process(delta: float) -> void:
	if finished: return
	if replicated:
		net_age+=delta
		var goal:=net_position+motion*minf(net_age,0.18)
		global_position=global_position.lerp(goal,1-exp(-28*delta))
		if trail: trail.advance(global_position,delta)
		return
	if not is_instance_valid(shooter):
		queue_free()
		return
	elapsed+=delta
	lifetime-=delta
	pulse-=delta
	if lifetime<=0:
		if id=="FireTrail": queue_free()
		else: detonate()
		return
	if settled:
		if is_instance_valid(stuck_to):
			global_position=stuck_to.to_global(stuck_at)
			if id=="CargoRocket" and not cosmetic:
				var force:=Vector3.UP*thrust*delta*30
				if stuck_to is RigidBody3D: stuck_to.apply_central_impulse(force)
				elif stuck_to is CharacterBody3D: stuck_to.velocity+=force/maxf(1,stuck_to.spec.mass)
				thrust*=pow(float(spec.burstDecay),delta*30)
		if id in ["Mine","Caltrop"] and elapsed>0.3 and nearest(float(spec.detonationRange)): detonate()
		if id=="FireTrail" and pulse<=0:
			pulse=0.15
			var enemy:=nearest(2.4)
			if enemy and not cosmetic: arena.damage(enemy,spec.damage,shooter,global_position)
		return
	if feed and (shooter.health<=0 or not shooter.accepts_player_input()): release_guidance()
	if feed:
		var yawed:=motion.rotated(Vector3.UP,-mouse_look.x*0.004)
		var heading:=atan2(-yawed.x,-yawed.z)
		var pitch:=clampf(asin(clampf(yawed.normalized().y,-1,1))-mouse_look.y*0.004,-PI*0.495,PI*0.495)
		motion=Vector3(-sin(heading)*cos(pitch),sin(pitch),-cos(heading)*cos(pitch))
		mouse_look=Vector2.ZERO
		motion=motion.normalized()*float(spec.speed)
	elif id in ["HomingMissile","Redeemer","MobileRedeemer","DFA"] and is_instance_valid(locked_target):
		var desired:=global_position.direction_to(locked_target.global_position+Vector3.UP*0.6)
		motion=motion.normalized().slerp(desired,1-exp(-2.8*delta))*float(spec.speed)
	if id in ["Caltrop","Grenade","Barrel","Striker"]: motion.y-=22*delta
	if id=="EnergyBall" and pulse<=0:
		pulse=0.12
		var victim:=nearest(float(spec.pulseScale))
		if victim and not cosmetic: arena.damage(victim,float(spec.damage)*pulse,shooter,global_position)
	var next:=global_position+motion*delta
	var hit: Dictionary=arena.trace(global_position,next,shooter)
	if hit.is_empty():
		global_position=next
	else:
		global_position=hit.position+hit.normal*0.03
		match id:
			"CargoRocket","RoofTurretStickyMine":
				settled=true
				stuck_to=arena.damage_owner(hit.collider)
				if stuck_to: stuck_at=stuck_to.to_local(global_position)
				lifetime=minf(lifetime,float(spec.get("burstLife",1.3)))
				thrust=float(spec.get("burstPower",0))
				if id=="CargoRocket": arena.play_at("BR5_CargoRocketBurst_SFX",global_position)
			"Grenade","Barrel","Caltrop":
				motion=motion.bounce(hit.normal)*0.63
				if motion.length_squared()<2 or id=="Caltrop": settled=true
			"FuelAirRPG":
				settled=true
				lifetime=minf(lifetime,0.5)
				arena.play_at("BR5_FuelAirRPGDisperse_SFX",global_position)
			_:
				if not cosmetic: arena.damage(hit.collider,spec.damage,shooter,hit.position)
				detonate()
				return
	orient()
	if trail: trail.advance(global_position,delta)

static func blast(manager, car, weapon: String, where: Vector3, only_visual: bool) -> void:
	var source: Dictionary=Parts.RULES.data.Projectiles[weapon]
	var rule: Dictionary=Parts.RULES.data.AreaDamage.get(source.get("areaDamage",""),{})
	var radius:=float(rule.get("maxDistance",source.get("pulseScale",4.0)))
	if only_visual: manager.show_explosion(where,radius)
	else: manager.explode(where,{"outer_radius":radius,"inner_radius":float(rule.get("minDistance",radius*0.4)),"blast_damage":float(rule.get("damage",source.damage))},car)

func detonate() -> void:
	if finished: return
	finished=true
	if replication_id and is_instance_valid(arena.observer):
		arena.observer.guided.finish(arena.observer,self)
	blast(arena,shooter,id,global_position,cosmetic)
	queue_free()

func _exit_tree() -> void:
	if is_instance_valid(trail) and trail.is_inside_tree() and not trail.is_queued_for_deletion(): trail.fade()
	release_guidance()
