extends Node3D

## Attach to one vehicle socket. Geometry and dummy transforms share a coordinate
## space in the Weapons cast, so the barrel/muzzle offset is relative to the gun.
const Geometry = preload("res://race/data/weapon_geometry.json")
const HIDE_MODELS := ["Tank","Autobot","Apache","Spitfire","F22","AC130"]
var barrels: Array[MeshInstance3D] = []
var ports: Array[Node3D] = []
var flashes: Array = []
var charge_effect: MeshInstance3D
var beam_effect: MeshInstance3D
var tracers: Array = []
var arena
var weapon := ""
var carried_missile:MeshInstance3D
var gunner
var source_car_id := ""
var gun_ports: Array[Node3D]=[]
var gun_rest: Dictionary={}

func restore_auto_guns() -> void:
	for gun in gun_rest:
		if is_instance_valid(gun): gun.basis=gun_rest[gun]

func _exit_tree() -> void:
	if is_instance_valid(carried_missile): carried_missile.show()
	restore_auto_guns()

func offset(part: String, base: String) -> Vector3:
	var placement: Dictionary = Geometry.data.positions
	var a: Array = placement[part]
	var b: Array = placement[base]
	return Vector3(a[0]-b[0],a[1]-b[1],a[2]-b[2])

func setup(manager, vehicle: Node3D, vehicle_id: String, slot: String, id: String, socket_override := "") -> void:
	arena = manager
	source_car_id=vehicle_id
	weapon = id
	var visual = vehicle.get_node_or_null("Visual")
	if not visual and vehicle.has_method("mount_position"):
		visual = vehicle
	var bodies := [id]
	var sockets := [slot.capitalize()+"Weapon1"]
	match id:
		"OrbitalStrikeCannon","Gunship","Bomber":
			sockets = ["SecondaryWeapon1"]
			# Bomber retains the original BR4 DFA dish and its emitter dummy.
			bodies = ["AirstrikeLauncher"]
		"RocketPod":
			bodies = ["RocketPodLeft","RocketPodRight"]
			sockets = ["SecondaryWeapon3","SecondaryWeapon4"]
		"MineDeployer","GrenadeDeployer","NitroBoost":
			sockets = ["SecondaryWeapon2"]
		"AC130AutoGun1","AC130AutoGun2":
			sockets = ["SecondaryWeapon"+id.right(1)]
	if vehicle_id=="Tank" and id.begins_with("AC130AutoGun"): sockets=["PrimaryWeapon1"]
	if not socket_override.is_empty() and id!="RocketPod": sockets=[socket_override]
	if id.begins_with("BR5_") and socket_override=="":
		var rules: Dictionary=preload("res://race/br5hd/source_rules.json").data.Weapons[id.trim_prefix("BR5_")]
		if rules.location==["rear"]: sockets=["SecondaryWeapon2"]
		elif rules.location==["special"]: sockets=["SecondaryWeapon1"]
	var carrier: Node3D = visual if visual else vehicle
	carrier.add_child(self)
	for i in bodies.size():
		var pivot := Node3D.new()
		var dummy = preload("res://race/mount_layout.gd").dummy(visual.rig,sockets[i],vehicle_id.begins_with("BR5_")) if visual else null
		add_child(pivot)
		if dummy:
			pivot.transform = global_transform.affine_inverse()*dummy.global_transform
			# The FBX node still has Director's local +Y nose; converted OBJ has -Z.
			# Vehicle Creation resets authoring gizmo scale on every mount.
			pivot.basis = pivot.basis.orthonormalized()*Basis(Vector3.RIGHT,PI/2)
			if vehicle_id == "Autobot" and slot == "secondary" and id == "MainGun":
				# This FBX socket presents its opposite face to the built-in cannon.
				pivot.rotate_object_local(Vector3.UP,PI)
		if vehicle_id == "Tank":
			pivot.basis = Basis.IDENTITY
			if id.begins_with("AC130AutoGun"): pivot.position.x+=0.4 if id.ends_with("2") else -0.4
		if not socket_override.is_empty() or vehicle_id.begins_with("BR5_"):
			pivot.basis=Basis.IDENTITY
			if id!="RocketPod" and (socket_override in ["SecondaryWeapon3","SecondaryWeapon4"] or socket_override.begins_with("LeftWeapon") or socket_override.begins_with("RightWeapon")):
				pivot.basis=Basis(Vector3.FORWARD,signf(pivot.position.x)*PI/2)
		if id.begins_with("BR5_"):
			preload("res://race/br5hd/parts.gd").build_mount(self,pivot,id.trim_prefix("BR5_"),visual)
			continue
		var body_name: String = bodies[i]
		var body
		if id in ["Gunship","OrbitalStrikeCannon"]:
			body=preload("res://race/br5hd/parts.gd").model("AirSupportAttach" if id=="Gunship" else "ArtilleryAttach")
		else: body=arena.model(body_name)
		if body:
			pivot.add_child(body)
			body.visible = not socket_override.is_empty() or vehicle_id not in HIDE_MODELS or arena.weapons.get(id,{}).has("designation")
		if body_name in ["MiniGun","DualMiniGun"]:
			var children := ["MiniGunBarrel"] if body_name=="MiniGun" else ["DualMiniGunBarrel1","DualMiniGunBarrel2"]
			for part_name: String in children:
				var part: MeshInstance3D = arena.model(part_name)
				body.add_child(part)
				part.position = offset(part_name,body_name)
				barrels.append(part)
		var count := 2 if id.begins_with("Dual") else 1
		for j in count:
			var muzzle := Node3D.new()
			pivot.add_child(muzzle)
			var port_id := body_name+"Flash"+str((i if bodies.size()>1 else j)+1)+"_Dummy"
			if body_name=="FlameThrower":
				port_id="FlamethrowerFlash1_Dummy"
			if Geometry.data.positions.has(port_id):
				muzzle.position = offset(port_id,body_name)
			ports.append(muzzle)
			var layers: Array = []
			var flash_names: Array = []
			match id:
				"MachineGun": flash_names=["MachineGunMuzzleFlash1","MachineGunMuzzleFlash2"]
				"DualMachineGun":
					var side := "Left" if j==0 else "Right"
					flash_names=["DualMachineGunMuzzleFlash"+side+"1","DualMachineGunMuzzleFlash"+side+"2"]
				"MiniGun": flash_names=["MiniGunMuzzleFlash1"]
				"DualMiniGun": flash_names=["DualMiniGunMuzzleFlash"+str(j+1)]
				"MainGun": flash_names=["MainGunMuzzleFlash1"]
				"GrenadeLauncher": flash_names=["GrenadeLauncherMuzzleFlash"]
				"AC130AutoGun1","AC130AutoGun2": flash_names=[id+"Flash1"]
			for layer_name: String in flash_names:
				var flash: MeshInstance3D = arena.model(layer_name)
				muzzle.add_child(flash)
				flash.hide()
				layers.append(flash)
			flashes.append(layers)
			var tracer_name := "FlameThrowerFlame" if id=="FlameThrower" else "Bullet"
			if slot!="secondary" and id != "Laser":
				var line: MeshInstance3D = arena.model(tracer_name)
				muzzle.add_child(line)
				line.top_level = true
				line.hide()
				tracers.append(line)
			if id=="Laser":
				charge_effect = arena.model("LaserCharge")
				beam_effect = arena.model("LaserBeam")
				pivot.add_child(charge_effect)
				pivot.add_child(beam_effect)
				charge_effect.position = offset("LaserCharge",body_name)
				beam_effect.position = offset("LaserBeam",body_name)
				charge_effect.hide()
				beam_effect.hide()

func flash(index: int, duration: float) -> void:
	for layer in flashes[index]:
		if layer.has_method("ignite"):
			layer.ignite()
			continue
		var last = layer.get_meta("fade",null) if layer.has_meta("fade") else null
		if last and last.is_valid():
			last.kill()
		layer.show()
		var size_factor := randf_range(2.0,2.4) if weapon=="MainGun" else randf_range(1,1.4)
		layer.rotation.z = randf_range(-PI,PI)
		layer.scale = Vector3(1,1,1.5)*size_factor
		var tween: Tween = layer.create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
		layer.set_meta("fade",tween)
		tween.tween_property(layer,"scale",Vector3.ONE*0.01,duration)
		tween.tween_callback(layer.hide)

func tracer(index: int, pose: Transform3D, distance: float, lifetime: float) -> void:
	if index >= tracers.size():
		return
	draw_tracer(tracers[index],pose,distance,lifetime,weapon in ["FlameThrower","BR5_FlameThrower","BR5_Flamer","BR5_FireTrail"])

static func draw_tracer(line: MeshInstance3D, pose: Transform3D, distance: float, lifetime: float, flame: bool, thickness := 1.0) -> void:
	var last = line.get_meta("fade",null) if line.has_meta("fade") else null
	if last and last.is_valid():
		last.kill()
	line.show()
	line.global_transform = pose
	line.scale = Vector3(thickness,thickness,1)
	if flame:
		line.rotate_object_local(Vector3.FORWARD,randf_range(-PI,PI))
		line.scale.z=maxf(0.001,distance/10.6)
	else:
		line.global_position-=pose.basis.z*distance
		line.scale.z=maxf(0.001,distance)
	var tween:=line.create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	line.set_meta("fade",tween)
	if flame:
		tween.tween_interval(1.0/32.0)
	else:
		tween.tween_property(line,"scale:z",0.001,lifetime)
	tween.tween_callback(line.hide)

func idle() -> void:
	for line in tracers:
		line.hide()
	for layers in flashes:
		for layer in layers:
			layer.hide()

func laser_visual(charge: float, distance: float) -> void:
	charge_effect.visible=charge>0
	charge_effect.scale=Vector3.ONE*maxf(0.001,charge)
	beam_effect.visible=charge>0 and distance>0
	# The mesh is one metre long along its local firing axis.
	beam_effect.scale=Vector3(maxf(0.001,charge),maxf(0.001,charge),maxf(0.001,distance))