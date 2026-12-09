extends RefCounted

## source_model is sampled synchronously, before the old actor is hidden or freed.
static func spawn(parent: Node3D, at: Vector3, type: String, source_model: Node3D = null, equipped_slots: Array = []) -> RigidBody3D:
	if not is_instance_valid(parent):
		return null
	var pose := Transform3D(Basis.IDENTITY, at)
	var velocity := Vector3.ZERO
	if is_instance_valid(source_model):
		pose.basis = source_model.global_basis.orthonormalized()
		if source_model is CharacterBody3D:
			velocity = source_model.velocity * 0.7
		elif source_model is RigidBody3D:
			velocity = source_model.linear_velocity
	var id := type.trim_suffix("_Object")
	if id.to_lower().begins_with("landmark"):
		# The hub performs the named permanent mesh swap and saves its Director ID.
		return null
	var rule: Dictionary = preload("res://worlds/destruction_rules.json").data.get(id.to_lower(),{})
	if rule.get("dust",false):
		_burst(parent,at,"PartDustExplosion_Texture",10,0.65,2.5,2.0,7.0)
	if rule.get("wood",false):
		_burst(parent,at,"PartDebrisWood_Texture",4,2.0,3.0,10.0,15.0)
	if type != "car" and (rule.get("delete",false) or not rule.get("explode",false)):
		return null
	if id == "car" and is_instance_valid(source_model):
		id = str(source_model.get("model_id"))
	var fixed_shell := source_model is StaticBody3D
	var layer := Node3D.new()
	layer.name = "Wreck"
	var path := "res://worlds/wrecks/%s.glb" % id
	if ResourceLoader.exists(path):
		var library: Node3D = load(path).instantiate()
		var charred := StandardMaterial3D.new()
		charred.albedo_texture = preload("res://worlds/textures/Debris_Texture.png")
		charred.cull_mode = BaseMaterial3D.CULL_DISABLED
		var parts := library.find_children("*","MeshInstance3D",true,false)
		if library is MeshInstance3D:
			parts.append(library)
		for part in parts:
			var shard := "Debris" in str(part.mesh.resource_name)
			_fragment(layer,part.mesh,charred,pose*part.transform if id.begins_with("BR5_") else pose,velocity,shard,fixed_shell and not shard)
		library.free()
	elif type == "car" and is_instance_valid(source_model):
		var visual = source_model.get_node_or_null("Visual")
		if visual and is_instance_valid(visual.rig):
			visual.set_damage_stage(3)
			for part in visual.rig.find_children("*","MeshInstance3D",true,false):
				if not part.visible or not part.mesh:
					continue
				var label := str(part.name).to_lower()
				if "siren" in label or "flash" in label or "wake" in label or "light" in label:
					continue
				var mat: Material = part.get_active_material(0)
				if mat is ShaderMaterial:
					mat = mat.duplicate()
				_fragment(layer,part.mesh,mat,part.global_transform,velocity,"wheel" in label)
			# The respawn path can reuse the same Visual node.
			visual.set_damage_stage(0)
	elif is_instance_valid(source_model):
		var spec: Dictionary = preload("res://race/data/destructibles.json").data.get(type,{})
		if spec.get("explosive", false):
			var material := StandardMaterial3D.new()
			material.albedo_texture = preload("res://worlds/textures/Debris_Texture.png")
			for part in source_model.find_children("*","MeshInstance3D",true,false):
				if part.visible and part.mesh:
					_fragment(layer,part.mesh,material,part.global_transform,velocity,false)
	# Weapon bodies use a separate FBX library. A mounted rocket pod contributes
	# two independent housings, both visible in the released death sequence.
	for slot: Dictionary in equipped_slots:
		var mount: Node3D = slot.assembly
		if not is_instance_valid(mount):
			continue
		for socket: Node3D in mount.get_children():
			for body in socket.get_children():
				if body is MeshInstance3D and body.visible and body.material_override == mount.arena.weapon_material:
					_fragment(layer,body.mesh,body.material_override,body.global_transform,velocity,true)
	if layer.get_child_count() == 0:
		layer.free()
		return null
	var focus: RigidBody3D
	if type == "car" and (source_model.get("player_controlled") or source_model.has_meta("remote_peer")):
		var largest := -1.0
		for part: RigidBody3D in layer.get_children():
			var bounds := (part.get_child(1) as CollisionShape3D).shape as BoxShape3D
			var volume := bounds.size.x * bounds.size.y * bounds.size.z
			if volume > largest:
				largest = volume
				focus = part
		# [M] Vehicle General States applies 45,000 units of upward impulse to
		# the chassis, then explodes wheels/glass/weapons off that moving shell.
		var mass: float = source_model.spec.mass
		var launch := Vector3(randf_range(-1000,1000),45000,randf_range(-1000,1000)) / mass
		for part: RigidBody3D in layer.get_children():
			part.gravity_scale = 39.24 / float(ProjectSettings.get_setting("physics/3d/default_gravity"))
			if part == focus:
				part.mass = mass
				part.linear_velocity = source_model.velocity + launch
				part.angular_velocity = Vector3(randf_range(-3.0,3.0),randf_range(-2.5,2.5),randf_range(-3.0,3.0))
			else:
				part.linear_velocity += launch * 0.7 + Vector3(randf_range(-4,4),8,randf_range(-4,4))
	# Impact callbacks can run during a physics overlap query.
	parent.call_deferred("add_child",layer)
	if type == "car":
		layer.tree_entered.connect(func():
			layer.create_tween().tween_callback(layer.queue_free).set_delay(6.0)
		, CONNECT_ONE_SHOT)
	return focus

static func _fragment(layer: Node3D, mesh: Mesh, material: Material, pose: Transform3D, momentum: Vector3, shard: bool, fixed := false) -> void:
	var piece := RigidBody3D.new()
	piece.freeze = fixed
	piece.collision_layer = 0 if shard else 1
	piece.collision_mask = 1
	piece.mass = 15.0 if shard else 280.0
	piece.linear_damp = 0.25
	piece.angular_damp = 0.8
	var bounds := mesh.get_aabb()
	piece.transform = Transform3D(pose.basis,pose*bounds.get_center())
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.material_override = material
	visual.position = -bounds.get_center()
	piece.add_child(visual)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = bounds.size.max(Vector3.ONE * 0.12) * 0.92
	shape.shape = box
	piece.add_child(shape)
	piece.linear_velocity = momentum + Vector3(randf_range(-4,4),randf_range(3,8),randf_range(-4,4)) * (1.0 if shard else 0.3)
	piece.angular_velocity = Vector3(randf_range(-3,3),randf_range(-2,2),randf_range(-3,3)) * (1.0 if shard else 0.25)
	layer.add_child(piece)


static func _burst(parent: Node3D, at: Vector3, texture: String, count: int, life: float, size: float, min_speed: float, max_speed: float) -> void:
	var dust := CPUParticles3D.new()
	dust.emitting = false
	dust.one_shot = true
	dust.explosiveness = 1.0
	dust.lifetime = life
	dust.amount = count
	dust.initial_velocity_min = min_speed
	dust.initial_velocity_max = max_speed
	dust.spread = 75
	dust.direction = Vector3.UP
	dust.gravity = Vector3.DOWN * 9.0
	dust.damping_min = 3
	dust.damping_max = 7
	dust.angular_velocity_min = -90
	dust.angular_velocity_max = 90
	var card := QuadMesh.new()
	card.size = Vector2.ONE * size
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_texture = load("res://worlds/textures/%s.png" % texture)
	card.material = mat
	dust.mesh = card
	dust.position = parent.to_local(at)
	dust.finished.connect(dust.queue_free)
	dust.tree_entered.connect(func():dust.emitting = true, CONNECT_ONE_SHOT)
	parent.call_deferred("add_child",dust)
