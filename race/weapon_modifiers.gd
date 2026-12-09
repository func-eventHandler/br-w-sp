extends Node3D

## Runtime effects owned by this arena. Weapon settings belong to the installed
## slot, so tuning one machine gun does not modify the shared weapon table.
var arena
var fires := {}
var crosshair := preload("res://race/aim_reticle.gd").new()
var aim_layer := CanvasLayer.new()
var aimed_vehicle: WeakRef
var aim_tick := -1
var counters: Array = []

func _ready() -> void:
	arena=get_parent()
	aim_layer.layer=9
	add_child(aim_layer)
	aim_layer.add_child(crosshair)
	arena.weapon_observed.connect(func(car,id,_index,_origin,_dir,_distance):
		if crosshair.visible and car.player_controlled:
			for slot in arena.rigs.get(car,[]):
				if slot.id==id and slot.channel=="primary":
					crosshair.fired()
					break)
	visibility_changed.connect(func(): if not is_visible_in_tree(): crosshair.hide())
	crosshair.hide()

func aim(car, mount, delta: float) -> void:
	if not is_instance_valid(mount) or mount.ports.is_empty(): return
	var pivot: Node3D=mount.ports[0].get_parent()
	if car.aiming_special() or not Campaign.cheat("mouse_aim") or not car.accepts_player_input() or DebugTools.dock or PhotoMode.camera:
		if pivot.has_meta("rest_basis"): pivot.basis=pivot.get_meta("rest_basis")
		aimed_vehicle=null
		crosshair.hide()
		return
	var camera:=get_viewport().get_camera_3d()
	if not camera: return
	if not pivot.has_meta("rest_basis"): pivot.set_meta("rest_basis",pivot.basis)
	var mouse:=get_viewport().get_mouse_position()
	var chase=car.chase_camera
	var orbit:bool=is_instance_valid(chase) and chase.tracks_primary()
	if orbit:
		mouse = get_viewport().get_visible_rect().size*0.5
	var origin:=camera.project_ray_origin(mouse)
	var end:=origin+camera.project_ray_normal(mouse)*1000
	var hit:Dictionary=arena.trace(origin,end,car)
	var point: Vector3 = hit.get("position",end)
	var port: Node3D = mount.ports[0]
	var dir := port.global_position.direction_to(point)
	if dir.length_squared()>0.99:
		var up:=Vector3.RIGHT if absf(dir.y)>0.99 else Vector3.UP
		pivot.global_basis=pivot.global_basis.orthonormalized().slerp(Basis.looking_at(dir,up),1.0-exp(-14.0*delta))
	aimed_vehicle=weakref(car)
	aim_tick=Engine.get_physics_frames()
	var crosshair_at:=mouse
	if orbit:
		var ray_end := port.global_position-port.global_basis.z.normalized()*1000.0
		var bullet: Dictionary = arena.trace(port.global_position,ray_end,car)
		var impact_at: Vector3 = bullet.get("position",ray_end)
		if not camera.is_position_behind(impact_at): crosshair_at=camera.unproject_position(impact_at)
	crosshair.position=crosshair_at-crosshair.size*0.5
	crosshair.show()

func _notification(what: int) -> void:
	if what in [NOTIFICATION_PAUSED,NOTIFICATION_DISABLED] and is_instance_valid(crosshair): crosshair.hide()

func resolve_target(collider):
	var node=collider
	while is_instance_valid(node):
		if node.has_meta("prop"): node=node.get_meta("prop")
		if arena.props.has(node) or node.has_method("take_damage") or node is RigidBody3D: return node
		node=node.get_parent()
	return null

func hit(collider, at: Vector3, direction: Vector3, shooter, mods: Dictionary) -> void:
	var target=resolve_target(collider)
	if not is_instance_valid(target): return
	var impulse:=direction.normalized()*float(mods.get("knockback",0))
	var stun:=float(mods.get("electric",0))
	if target.has_meta("remote_peer") and arena.observer:
		var observer=arena.observer
		var id: String=target.get_meta("remote_peer")
		if observer.frames.has(id) and (stun>0 or not impulse.is_zero_approx()):
			observer.online.broadcast_world("car_modifier",{"generation":observer.frames[id].generation,"s":stun,"v":impulse},true,id)
	elif stun>0 or not impulse.is_zero_approx():
		var handled:=false
		if arena.world_sync:
			handled=arena.world_sync.request_modifier(target,impulse,stun,at)
		var grid=arena.get_parent().get("grid")
		if not handled and grid and not grid.is_host():
			var index:int=grid.race.cars.find(target)
			if index>0:
				Online.broadcast_world("grid_modifier",{"i":index,"v":impulse,"s":stun,"p":at},true,Online.transport.world_authority_id)
				handled=true
		if not handled: apply_motion(target,impulse,stun,at)
	if stun>0:
		arena.particles.spark(at)
	var dps:=float(mods.get("burn",0))
	if dps>0:
		var id: int=target.get_instance_id()
		var next: float=fires.get(id,{}).get("tick",0.25)
		fires[id]={"target":weakref(target),"owner":weakref(shooter),"left":3.0,"tick":next,"dps":dps,"at":target.to_local(at)}

func receive_motion(node,data: Dictionary) -> void:
	var impulse=data.get("v")
	var point=data.get("p")
	if not impulse is Vector3 or not impulse.is_finite() or not point is Vector3 or not point.is_finite(): return
	var anchor:Vector3=node.global_position+(point-node.global_position).limit_length(12)
	apply_motion(node,impulse.limit_length(60),clampf(float(data.get("s",0)),0,6),anchor)

func apply_motion(node, impulse: Vector3, stun: float, at: Vector3) -> void:
	if stun>0 and arena.props.has(node) and arena.props[node].stats.explosive: node.set_meta("electric_blast",true)
	var loose=node.get_node_or_null("DisplacedTraffic")
	if node is RigidBody3D: loose=node
	if loose is RigidBody3D:
		loose.apply_central_impulse(impulse*loose.mass)
		if stun>0: loose.apply_torque_impulse(Vector3.UP*loose.mass*stun)
	elif node.has_method("apply_car_impulse"):
		node.apply_car_impulse(impulse*float(node.spec.mass),at)
		if stun>0: node.stun_remaining=maxf(stun,node.stun_remaining)

func counter(attacker, at: Vector3, amount: float) -> void:
	if amount<=0 or not is_instance_valid(attacker) or attacker.get("player_controlled")!=true or not Campaign.cheat("hitcounters"): return
	var label:=Label3D.new()
	label.text=str(snappedf(amount,0.1))
	label.billboard=BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test=true
	label.fixed_size=true
	label.pixel_size=0.001
	label.font_size=19
	label.modulate=Color("#ffd45e")
	add_child(label)
	label.global_position=at
	counters.append(label)
	if counters.size()>48:
		var oldest=counters.pop_front()
		if is_instance_valid(oldest): oldest.queue_free()
	var tween:=label.create_tween().set_parallel(true)
	tween.tween_property(label,"position:y",label.position.y+1.4,0.65)
	tween.tween_property(label,"modulate:a",0,0.4).set_delay(0.25)
	tween.chain().tween_callback(label.queue_free)

func _physics_process(delta: float) -> void:
	if crosshair.visible:
		var car=aimed_vehicle.get_ref() if aimed_vehicle else null
		crosshair.visible=Engine.get_physics_frames()-aim_tick<=2 and is_instance_valid(car) and car.is_visible_in_tree() and car.driving_enabled and car.health>0 and not DebugTools.dock and not PhotoMode.camera and car.get_viewport().get_camera_3d()==car.chase_camera
	for id in fires.keys():
		var fire: Dictionary=fires[id]
		var target=fire.target.get_ref()
		var shooter=fire.owner.get_ref()
		if not is_instance_valid(target) or target.is_queued_for_deletion() or not is_instance_valid(shooter):
			fires.erase(id)
			continue
		fire.left-=delta
		fire.tick-=delta
		if fire.tick<=0:
			fire.tick+=0.25
			var at: Vector3=target.to_global(fire.at)
			arena.particles.add_particle(0,at,0.85,0.22,0.18)
			arena.damage(target,fire.dps*0.25,shooter,at)
		if fire.left<=0: fires.erase(id)
