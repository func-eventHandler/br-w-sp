extends Node3D

const Trail = preload("res://race/projectile_trail.gd")
var arena
var shooter
var cosmetic := false
var weapon: String
var data: Dictionary
var motion: Vector3
var life: float
var age := 0.0
var settled := false
var counted_bounces := 0
var last_bounce_age := -1.0
var pulses := 0
var pulse_time := 0.0
var smoke_time := 0.0
var across := Vector3.RIGHT
var trail
var visual: MeshInstance3D

func launch(manager, vehicle, id: String, spec: Dictionary, origin: Vector3, direction: Vector3) -> void:
	arena = manager
	shooter = vehicle
	weapon = id
	data = spec
	across = vehicle.global_basis.x.normalized()
	if not cosmetic:
		arena.weapon_observed.emit(vehicle,id,0,origin,direction,0.0)
	var model_name := "Rocket"
	var speed := 160.0 # Five metres per 32 Hz Director frame.
	life = 4.0
	match weapon:
		"MineDeployer","GrenadeDeployer":
			model_name = "Mine" if weapon=="MineDeployer" else "Grenade1"
			life = 25.0
			speed = 0.0
		"GrenadeLauncher":
			model_name = "Grenade"
			speed = 100.0
			life = 2.0
		"MainGun":
			model_name = "Shell"
			speed = 240.0
		"AirstrikeLauncher":
			model_name = "AirstrikeBeacon"
			life = 5.0
	motion = direction*speed
	if weapon=="GrenadeDeployer":
		motion = direction*25.0 + Vector3(randf_range(-12.5,12.5),randf_range(0,12.5),0)
	if weapon=="AirstrikeLauncher":
		motion += Vector3.DOWN * 2.24
	arena.add_child(self)
	global_position = origin
	if id=="RocketPod":
		add_to_group("flight_hud_missiles")
		set_meta("flight_source",weakref(vehicle))
	if direction.length_squared() > 0.1:
		look_at(origin+direction,Vector3.UP)
	if id=="AirstrikeLauncher":
		arena.play_at("AirstrikeJet_SFX",global_position,-6,75,300,self)
	visual = arena.model(model_name)
	add_child(visual)
	if weapon in ["RocketPod","MainGun"]:
		trail = Trail.new()
		arena.add_child(trail)
		trail.advance(origin,1)
	if weapon == "RocketPod":
		var flame = arena.model("RocketFlame")
		visual.add_child(flame)
		flame.position.z = 0.5
	elif weapon=="MineDeployer":
		var floor_hit: Dictionary = arena.trace(origin,origin+Vector3.DOWN*180,shooter)
		if floor_hit.is_empty():
			queue_free()
			return
		global_position = floor_hit.position+floor_hit.normal*0.03
		settled = true
		arena.play_weapon_at("Mine1_SFX",shooter,global_position)

func _physics_process(delta: float) -> void:
	if not is_instance_valid(shooter):
		queue_free()
		return
	age += delta
	life -= delta
	if life <= 0:
		if weapon in ["GrenadeLauncher","RocketPod","MainGun"]:
			impact()
		else:
			queue_free()
		return
	if settled and weapon=="AirstrikeLauncher":
		strike(delta)
		return
	if weapon in ["MineDeployer","GrenadeDeployer","GrenadeLauncher"] and age > 0.05:
		for car in arena.rigs:
			if is_instance_valid(car) and car != shooter and car.health > 0 and car.global_position.distance_squared_to(global_position) <= 16.0:
				impact()
				return
	if settled:
		return
	var grenade := weapon in ["GrenadeLauncher","GrenadeDeployer"]
	if grenade:
		motion.y -= 22.0*delta
	if weapon=="GrenadeLauncher":
		smoke_time -= delta
		if smoke_time<=0.0:
			smoke_time = 0.045
			emit_smoke()
	var next := global_position+motion*delta
	var hit: Dictionary = arena.trace(global_position,next,shooter)
	if hit.is_empty():
		global_position = next
	elif grenade:
		# A resting shell can report successive ticks against the same floor.
		if data.has("bounce_gain") and age-last_bounce_age>=0.08 and motion.dot(hit.normal)<-2.0:
			counted_bounces=mini(counted_bounces+1,3)
			last_bounce_age=age
		if not cosmetic and data.has("mods"): arena.modifiers.hit(hit.collider,hit.position,motion.normalized(),shooter,data.mods)
		global_position = hit.position+hit.normal*0.12
		motion = motion.bounce(hit.normal)*(0.90 if weapon=="GrenadeLauncher" else 0.75)
		if motion.length_squared() < 1.0:
			settled = true
	elif weapon=="AirstrikeLauncher":
		global_position = hit.position+hit.normal*0.05
		settled = true
		arena.play_at("AirstrikeJet_SFX",global_position,-6,75,300,self)
	else:
		global_position = hit.position
		if not cosmetic and data.has("mods"): arena.modifiers.hit(hit.collider,hit.position,motion.normalized(),shooter,data.mods)
		impact()
		return
	if trail:
		if weapon=="RocketPod":
			visual.get_child(0).scale = Vector3.ONE*randf_range(1.0,3.0)
		trail.advance(global_position,delta)
		visual.rotate_z(deg_to_rad(25.0)*32.0*delta)

func strike(delta: float) -> void:
	pulse_time -= delta
	if pulse_time > 0:
		return
	var i := 20-pulses
	var offset := across*(4.0*i-24.0) + global_basis.z*(4 if i%2 else -4)
	var target := global_position+offset+Vector3(randf_range(-1,1),0,randf_range(-1,1))
	var ground: Dictionary = arena.trace(target+Vector3.UP*100,target+Vector3.DOWN*120,shooter)
	if not ground.is_empty():
		target = ground.position
	_explode(target,"RocketPodExplosion_SFX")
	pulses += 1
	pulse_time = 1.0/32.0
	if pulses>=20:
		queue_free()

func impact() -> void:
	if is_instance_valid(trail):
		trail.advance(global_position,1.0)
		trail.fade()
		trail = null
	var sound_name := "RocketPodExplosion_SFX"
	if weapon == "MainGun":
		sound_name = "MainGunExplosion_SFX"
	elif weapon == "GrenadeLauncher":
		sound_name = "GrenadeExplosion_SFX"
	elif weapon in ["MineDeployer","GrenadeDeployer"]:
		sound_name = "MineGrenadeExplosion_SFX"
	_explode(global_position,sound_name)
	if data.has("echo_delay"):
		var echo:=data.duplicate()
		echo.blast_damage*=float(data.echo_damage)
		var delay: Tween=arena.create_tween()
		delay.tween_interval(float(data.echo_delay))
		delay.tween_callback(arena.echo_blast.bind(global_position,echo,weakref(shooter),sound_name,cosmetic))
	queue_free()

func _explode(at: Vector3, sound_name: String) -> void:
	if cosmetic:
		arena.show_explosion(at,maxf(3.5,float(data.outer_radius)),sound_name)
	else:
		var spec:=data
		if counted_bounces>0:
			spec=data.duplicate()
			spec.blast_damage*=1.0+counted_bounces*float(data.bounce_gain)
		if data.get("mods",{}).get("blast",false):
			spec=spec.duplicate()
			spec.outer_radius*=1.5
			spec.blast_damage*=1.5
		arena.explode(at,spec,shooter,sound_name)

func emit_smoke() -> void:
	var puff := Sprite3D.new()
	puff.texture = preload("res://race/art/GrenadeSmoke.png")
	puff.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	puff.pixel_size = 0.014
	puff.modulate.a = 0.55
	arena.add_child(puff)
	puff.global_position = global_position
	var tween := puff.create_tween().set_parallel(true)
	tween.tween_property(puff,"scale",Vector3.ONE*2.3,0.35)
	tween.tween_property(puff,"modulate:a",0,0.35)
	tween.chain().tween_callback(puff.queue_free)

func _exit_tree() -> void:
	if is_instance_valid(trail) and trail.is_inside_tree() and not trail.is_queued_for_deletion():
		trail.fade()
