extends RefCounted

const GEOMETRY := preload("res://race/br5hd/geometry.json")
const RULES := preload("res://race/br5hd/source_rules.json")
const MODELS := "res://race/br5hd/models/"
static var metal: StandardMaterial3D
static var effects: StandardMaterial3D
static var effect_materials: Dictionary={}

static func textured_effect(texture_name: String) -> Material:
	if not effect_materials.has(texture_name):
		var material: StandardMaterial3D=effects.duplicate()
		material.albedo_texture=load("res://race/br5hd/textures/"+texture_name+"_Texture.png")
		effect_materials[texture_name]=material
	return effect_materials[texture_name]

static func model(id: String) -> Node3D:
	var mesh_id:=id
	if id.begins_with("RoofTurret") and GEOMETRY.data.has(id+"Base"): mesh_id=id+"Base"
	if id=="RedeemerMissile" or id=="MobileRedeemerMissile": mesh_id="Redeemer"
	if not GEOMETRY.data.has(mesh_id): return null
	var root: Node3D=load(MODELS+mesh_id+".glb").instantiate()
	if metal==null:
		metal=StandardMaterial3D.new()
		metal.albedo_texture=load("res://race/br5hd/textures/Weapons_Texture.png")
		metal.normal_enabled=true
		metal.normal_texture=load("res://race/br5hd/textures/WeaponsNormalMap_Texture.png")
		effects=StandardMaterial3D.new()
		effects.albedo_texture=load("res://race/br5hd/textures/AdditiveEffects_Texture.png")
		effects.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
		effects.blend_mode=BaseMaterial3D.BLEND_MODE_ADD
		effects.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
		effects.cull_mode=BaseMaterial3D.CULL_DISABLED
	var meshes:=root.find_children("*","MeshInstance3D",true,false)
	if root is MeshInstance3D: meshes.append(root)
	for part: MeshInstance3D in meshes:
		var label:=str(part.name)
		if label.contains("Glow") or label.contains("Charge") or label.contains("Beam") or label.contains("Ring") or id in ["EnergyBall","RoofTurretFlakTrail"]:
			if id=="EnergyBall" and not label.contains("Shock"):
				part.material_override=textured_effect("EnergyBall")
			elif id=="RoofTurretFlakTrail":
				part.material_override=textured_effect("FlakTrail")
			else: part.material_override=effects
			if label.contains("Charge") or label.contains("Beam") or label.contains("Ring"): part.hide()
		else: part.material_override=metal
	if id!=mesh_id and id.ends_with("RedeemerMissile"):
		var missile=root.find_child("*RedeemerMissile*",true,false)
		if missile:
			missile.get_parent().remove_child(missile)
			root.free()
			root=missile
			root.transform=Transform3D.IDENTITY
	return root

static func effect_mesh(id: String) -> MeshInstance3D:
	var scene:=model(id)
	var part:=scene as MeshInstance3D
	if not part: part=scene.find_children("*","MeshInstance3D",true,false)[0]
	var result:=MeshInstance3D.new()
	result.mesh=part.mesh
	result.material_override=textured_effect("FlakTrail") if id=="RoofTurretFlakTrail" else effects
	result.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	scene.free()
	return result

static func beam(mount, pose: Transform3D, length: float, thickness: float, lifetime: float) -> void:
	var line: MeshInstance3D=mount.beam_effect
	if not line: return
	var old=line.get_meta("fade") if line.has_meta("fade") else null
	if old and old.is_valid(): old.kill()
	line.top_level=true
	# Both original beam meshes extend one metre forward from the emitter.
	line.global_transform=pose.scaled_local(Vector3(thickness,thickness,maxf(0.01,length)))
	line.reset_physics_interpolation()
	line.show()
	var fade:=line.create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	line.set_meta("fade",fade)
	fade.tween_interval(lifetime).finished.connect(line.hide)

static func auto_gun_muzzle(gun: MeshInstance3D) -> Node3D:
	var marker:=gun.get_node_or_null("BR5AutoGunMuzzle") as Node3D
	if marker: return marker
	# The exported Panzer meshes omit the fire dummy used by AutoGunsScript.
	# Average the foremost ring of vertices to place a muzzle at the actual bore.
	var vertices: PackedVector3Array=gun.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var tip_z:=gun.get_aabb().position.z
	var center:=Vector3.ZERO
	var count:=0
	for point in vertices:
		if point.z<=tip_z+0.012:
			center+=point
			count+=1
	marker=Node3D.new()
	marker.name="BR5AutoGunMuzzle"
	gun.add_child(marker)
	marker.position=center/maxi(1,count)
	return marker

static func build_mount(mount, pivot: Node3D, id: String, visual: Node3D) -> void:
	var body_name: String={"RearStriker":"StrikerLauncher","MobileRedeemer":"Redeemer"}.get(id,id)
	var carried:MeshInstance3D
	if mount.source_car_id=="BR5_Scud" and id in ["Redeemer","MobileRedeemer"] and visual:
		carried=visual.rig.find_child("ScudMissile",true,false) as MeshInstance3D
	mount.carried_missile=carried
	var body:=model(body_name) if not carried else null
	var markers: Array=[]
	if carried:
		markers=[carried]
	elif body:
		pivot.add_child(body)
		mount.beam_effect=body.find_child(id+"Beam",true,false) as MeshInstance3D
		mount.charge_effect=body.find_child(id+"Charge",true,false) as MeshInstance3D
		markers=body.find_children("*Fire*_Dummy","Node3D",true,false)
		if id=="MiniGun":
			mount.barrels.assign(body.find_children("*Barrel","MeshInstance3D",true,false))
	else:
		# The boss specials use emitters on the car prefab itself.
		var stem: String={"AutoGuns":"AutoGun","MainGun":"MainGun","Flamer":"Flame","FireTrail":"Exhaust"}.get(id,id)
		if visual and visual.rig:
			markers=visual.rig.find_children("*"+stem+"*Fire*_Dummy","Node3D",true,false)
			if id=="FireTrail":
				for wheel in visual.wheels:
					if "wheel_lb" in str(wheel.name).to_lower() or "wheel_rb" in str(wheel.name).to_lower(): markers.append(wheel)
			if id=="AutoGuns" and markers.is_empty():
				for side in ["Left","LeftBack","Right","RightBack"]:
					var gun=visual.rig.find_child("PanzerTruck"+side+"Gun",true,false)
					if gun: markers.append(auto_gun_muzzle(gun))
				if markers.is_empty():
					# Other cars can fit a single Panzer gun to a normal roof socket.
					var panzer: Node3D=load("res://vehicles/models/br5hd/BR5_PanzerTruck.glb").instantiate()
					var gun: MeshInstance3D=panzer.find_child("PanzerTruckLeftGun",true,false)
					gun.get_parent().remove_child(gun)
					panzer.free()
					pivot.add_child(gun)
					gun.transform=Transform3D.IDENTITY
					var paint:=StandardMaterial3D.new()
					paint.albedo_texture=preload("res://vehicles/textures/br5hd/PanzerTruckSkin1_Texture.png")
					gun.material_override=paint
					markers.append(auto_gun_muzzle(gun))
	var rear_limits: Dictionary={"BR5_Schoolbus:RoofTurretMachineGun":40,"BR5_ArmoredTruck:RoofTurretFlak":30,"BR5_Undertaker:RoofTurretStickyMines":40,"BR5_Camper:RoofTurretRockets":60}
	var car=visual.get_parent() if visual else null
	var vehicle_id:=str(mount.source_car_id)
	var traverse:=float(rear_limits.get(vehicle_id+":"+id,180))
	if traverse<180: pivot.rotate_y(PI)
	if id.begins_with("RoofTurret") or id=="MainGun":
		var swivel=body.find_child(id+"Body" if id=="RoofTurretFlak" else id,true,false) if body else null
		if not swivel: swivel=pivot
		var elevation=body.find_child("RoofTurretFlakCenter_Dummy",true,false) if id=="RoofTurretFlak" else null
		if elevation and id=="RoofTurretFlak":
			for i in [1,2]:
				var barrel=body.find_child("RoofTurretFlakBarrel"+str(i),true,false)
				if barrel: barrel.reparent(elevation,true)
		mount.gunner=preload("res://race/br5hd/gunner_view.gd").new()
		mount.add_child(mount.gunner)
		mount.gunner.configure(car,swivel,elevation if elevation else swivel,traverse<180,traverse)
	if markers.is_empty(): markers=[null]
	for marker in markers:
		var port:=Node3D.new()
		pivot.add_child(port)
		if marker:
			port.position=pivot.to_local(marker.global_position)
			if carried: port.global_basis=carried.global_basis.orthonormalized()
			if mount.gunner: port.reparent(marker,true)
			if id=="AutoGuns":
				mount.gun_ports.append(marker)
				var gun: Node3D=marker.get_parent_node_3d()
				mount.gun_rest[gun]=gun.basis
		mount.ports.append(port)
		var preset:=str(RULES.data.Weapons[id].get("muzzleFlash","None"))
		if id=="AutoGuns": preset="AutoGunMuzzleFlash"
		if id=="MainGun": preset="MainGunMuzzleFlash"
		var flash=preload("res://race/br5hd/muzzle_flash.gd").new()
		port.add_child(flash)
		flash.configure(preset)
		mount.flashes.append([flash])
		var line=mount.arena.model("FlameThrowerFlame") if id in ["Flamer","FlameThrower","FireTrail"] else effect_mesh("RoofTurretFlakTrail" if id=="RoofTurretFlak" else "Bullet")
		port.add_child(line)
		line.top_level=true
		line.hide()
		mount.tracers.append(line)
