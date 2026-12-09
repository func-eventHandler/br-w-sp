extends Node3D

const MOUNTS := preload("res://worlds/defense_mounts.json")
const SAM_BLAST := {"blast_damage":30.0,"inner_radius":3.0,"outer_radius":8.0}
const TEMPO := 32.0

signal cash_collected
var cash: Array[Sprite3D] = []
var target
var arena
var world
var sites: Array[Dictionary] = []
var rockets: Array[Dictionary] = []
var in_world := false
var effects := StandardMaterial3D.new()
const Trail := preload("res://race/projectile_trail.gd")

func setup(region, player, combat) -> void:
	world = region
	target = player
	arena = combat
	arena.prop_destroyed.connect(_on_prop_destroyed)
	in_world = region.layout_id.begins_with("World")
	effects.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	effects.cull_mode = BaseMaterial3D.CULL_DISABLED
	effects.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	effects.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	effects.albedo_texture = load("res://worlds/textures/Effects_Texture.png")
	for kind in ["MountedGun", "SamSite"]:
		var enabled: bool = region.sam_sites_enabled if kind == "SamSite" else (region.mounted_guns_enabled and in_world)
		var sockets: Dictionary = MOUNTS.data[kind]
		for base in region.props.get(kind + "_Object", []):
			var turret: Node3D = region._instance(kind + "Weapon")
			region._prepare(turret, false)
			base.add_child(turret)
			turret.position = _vector(sockets.pivot)
			var ports: Array[Node3D] = []
			for i in sockets.muzzles.size():
				var port := Node3D.new()
				turret.add_child(port)
				port.position = _vector(sockets.muzzles[i])
				if kind == "MountedGun":
					var flash: Node3D = region._instance("MountedGunMuzzleFlash" + ("Left" if i == 0 else "Right"))
					port.add_child(flash)
					for part in region._mesh_nodes(flash):
						part.material_override = effects
					flash.hide()
				ports.append(port)
			sites.append({"kind":kind,"enabled":enabled,"base":base,"turret":turret,"ports":ports,"barrel":0,"delay":0.0,
				"waypoint":_nearest_waypoint(base.global_position) if not in_world else -1,"passed":false})

## MountedWeaponSpawnItem uses ten CashWorld pickups spaced around the base.
func _on_prop_destroyed(id: String, origin: Vector3, _attacker: Node) -> void:
	if id not in ["SamSite_Object","MountedGun_Object"]:
		return
	var radius := 12.5 if id == "SamSite_Object" else 7.0
	var basis := Basis.IDENTITY
	for site in sites:
		if is_instance_valid(site.base) and site.base.global_position.is_equal_approx(origin):
			basis = site.base.global_basis.orthonormalized()
			break
	var space := get_world_3d().direct_space_state
	for i in 10:
		var start := origin + Vector3.UP*0.5 + (-basis.z).rotated(basis.y,TAU*i/10.0)*radius
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(start,start+Vector3.DOWN*500,1))
		if not hit.is_empty():
			if arena.world_sync and arena.world_sync.spawn_loot("Cash",hit.position+Vector3.UP*1.5,"defense"):
				continue
			var reward := Sprite3D.new()
			reward.texture = preload("res://race/art/Cash.png")
			reward.pixel_size = 2.0/reward.texture.get_height()
			reward.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			add_child(reward)
			reward.global_position = hit.position + Vector3.UP*1.5
			cash.append(reward)

func _vector(v: Array) -> Vector3:
	return Vector3(v[0], v[1], v[2])

func _nearest_waypoint(at: Vector3) -> int:
	var nearest := -1
	var best := INF
	for i in world.route.size():
		var distance := at.distance_squared_to(world.route[i])
		if distance < best:
			best = distance
			nearest = i
	return nearest

func _physics_process(delta: float) -> void:
	if not is_instance_valid(target) or not target.is_inside_tree():
		return
	for i in range(cash.size()-1,-1,-1):
		if not target.has_meta("block_pickups") and target.health>0 and cash[i].global_position.distance_squared_to(target.global_position) < 9.0:
			cash[i].queue_free()
			cash.remove_at(i)
			cash_collected.emit()
	for site in sites:
		if not is_instance_valid(site.base) or site.base.is_queued_for_deletion() or site.passed or not site.enabled:
			continue
		var turret: Node3D = site.turret
		var sam: bool = site.kind == "SamSite"
		var range_m := (150.0 if in_world else 350.0) if sam else 85.0
		var candidate = null
		var distance := INF
		var humans: Array = arena.observer.human_targets() if arena.observer else [target]
		for human in humans:
			if human.health<=0 or (in_world and ((sam and human.model_id!="Apache") or (not sam and human.spec.get("family")!="Cars"))):
				continue
			var d: float = turret.global_position.distance_to(human.global_position)
			if d<distance:
				candidate=human
				distance=d
		if not candidate or distance > range_m:
			if distance < 750:
				turret.rotate_y(deg_to_rad(delta * TEMPO))
			continue
		if not in_world and distance < 45 and absi(_nearest_waypoint(candidate.global_position) - int(site.waypoint)) <= 3:
			site.passed = true
			continue
		var aim: Vector3 = candidate.global_position + Vector3.UP * 0.6
		var direction := turret.global_position.direction_to(aim)
		if direction.length_squared() > 0.99 and absf(direction.dot(Vector3.UP)) < 0.999:
			var desired := Basis.looking_at(direction)
			turret.global_basis = desired if sam else turret.global_basis.orthonormalized().slerp(desired, 1.0 - pow(0.75, delta * TEMPO))
		site.delay += delta
		var period := (22.0 if sam else 7.0) / TEMPO
		if site.delay < period:
			continue
		site.delay -= period
		var port: Node3D = site.ports[site.barrel]
		site.barrel = (int(site.barrel) + 1) % site.ports.size()
		if sam:
			_launch(site.base, port, candidate)
		else:
			arena.mounted_shot(site.base,port,port.global_position.direction_to(aim),randi_range(1,3))
			var flash: Node3D = port.get_child(0)
			flash.scale = Vector3(2.5,2.5,randf_range(3.1,3.7))
			flash.show()
			flash.create_tween().tween_callback(flash.hide).set_delay(3.0/TEMPO)
	for i in range(rockets.size() - 1, -1, -1):
		_advance_rocket(i, delta)

func _launch(base: Node3D, port: Node3D, candidate: Node3D) -> void:
	var rocket: Node3D = arena.model("Rocket")
	add_child(rocket)
	rocket.global_transform = port.global_transform
	rocket.add_to_group("flight_hud_missiles")
	rocket.set_meta("flight_source",weakref(base))
	rocket.set_meta("flight_seeker",weakref(candidate))
	var trail := Trail.new()
	add_child(trail)
	trail.advance(port.global_position,1.0)
	rockets.append({"body":rocket,"trail":trail,"owner":weakref(base),"target":weakref(candidate),
		"velocity":-port.global_basis.z * (5.0 * TEMPO),"life":3.0})
	arena.play_at("RocketPodLaunch_SFX", port.global_position)

func _advance_rocket(index: int, delta: float) -> void:
	var shot: Dictionary = rockets[index]
	var missile: Node3D = shot.body
	var next: Vector3 = missile.global_position + shot.velocity * delta
	var fired_by: Node3D = shot.owner.get_ref()
	var hit: Dictionary = arena.trace(missile.global_position, next, fired_by)
	var intended: Node3D = shot.target.get_ref()
	var impact: bool = not hit.is_empty() or (is_instance_valid(intended) and next.distance_squared_to(intended.global_position) < 36.0)
	shot.life -= delta
	if impact or shot.life <= 0.0:
		if impact:
			var where: Vector3 = hit.get("position", next)
			arena.explode(where, SAM_BLAST, fired_by,"RocketPodExplosion_SFX")
		shot.trail.advance(hit.get("position",next),1.0)
		shot.trail.fade()
		missile.queue_free()
		rockets.remove_at(index)
		return
	missile.global_position = next
	missile.rotate_object_local(Vector3.FORWARD, deg_to_rad(25* TEMPO * delta))
	shot.trail.advance(next,delta)
