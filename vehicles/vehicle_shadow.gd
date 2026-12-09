extends MeshInstance3D

## Original ShadowScale entries in Globals.txt refer to a one-metre square mesh.
const SCALES := {"Tank":16.5,"Taxi":11.21614,"Rebel":10.47961,"Bullet350":9.0876,
	"ViceV80":9.006658,"Fennek":10.06649,"Hound":10.17914,"PetiteXs":7.078663,
	"PhaserGti":9.581443,"Police":11.21614,"Rally7":9.280262,"BigTruck":16.74802,
	"Sunstorm":10.06979,"MonsterTruck":9.41555,"Autobot":4.0}
const RECEIVER_LAYER := 1 << 17
var vehicle: Node3D
var preview := false
var sky_vehicle := false
var opacity := 0.85
var clearance := 0.4
var shade := StandardMaterial3D.new()
var ray := PhysicsRayQueryParameters3D.new()
var last_pose := Transform3D.IDENTITY
var stationary_elapsed := 0.25

func configure(visual: Node3D, spec: Dictionary, bounds: AABB, is_preview: bool) -> void:
	vehicle = visual
	ray.collision_mask = RECEIVER_LAYER
	var owner_body := visual.get_parent() as CollisionObject3D
	if owner_body: ray.exclude = [owner_body.get_rid()]
	preview = is_preview
	sky_vehicle = spec.family == "Planes"
	clearance = clampf(bounds.size.y*0.32,0.25,1.2)
	var traffic: bool = spec.family == "Traffic"
	opacity = 0.55 if traffic else (0.75 if preview else 0.85)
	var diameter := float(spec.get("shadow_scale",SCALES.get(spec.model, bounds.size.length() * 0.7)))
	if spec.get("br3",false):
		# Imported FBXs can have a scaled mesh parent. Keep the ray above the hull.
		var hull=visual.proxy
		if is_instance_valid(hull):
			var local:=Transform3D.IDENTITY
			var part: Node3D=hull
			while part!=visual and part!=null:
				local=part.transform*local
				part=part.get_parent_node_3d()
			var box: AABB=local*hull.get_aabb()
			clearance=maxf(clearance,box.end.y+0.35)
	if traffic:
		diameter = (bounds.size.length() * 0.5 + 0.7) * 1.5
	var file_name: String = "defaultcarshadow_texture.png" if traffic else spec.textures.get("shadow", "defaultcarshadow_texture.png" if spec.get("br5",false) else "")
	if file_name.is_empty():
		return
	var plane := PlaneMesh.new()
	plane.size = Vector2(spec.shadow_size[0],spec.shadow_size[1]) if spec.has("shadow_size") else Vector2.ONE * diameter
	mesh = plane
	shade.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shade.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shade.cull_mode = BaseMaterial3D.CULL_DISABLED
	shade.albedo_texture = load("res://vehicles/textures/" + file_name)
	shade.albedo_color = Color(0, 0, 0, opacity)
	shade.render_priority = -5
	material_override = shade
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	position.y = 0.025


func _physics_process(delta: float) -> void:
	if not mesh or not is_instance_valid(vehicle) or not vehicle.is_inside_tree():
		return
	var pose := vehicle.global_transform
	stationary_elapsed += delta
	# The receiving terrain is static. Recheck a parked car periodically for world edits.
	if stationary_elapsed < 0.25 and pose == last_pose: return
	stationary_elapsed = 0.0
	last_pose = pose
	var location := pose.origin
	# The FBX origin can sit below the wheel contact patch. Cast straight down
	# from the lower chassis onto fixed scenery only; loose rigs cannot receive it.
	ray.from = location + Vector3.UP * clearance
	ray.to = location + Vector3.DOWN * (350.0 if sky_vehicle else 12.0)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty() or float(hit.position.y) > location.y + clearance or hit.normal.y < 0.15:
		if preview and get_viewport() is SubViewport and get_viewport().own_world_3d:
			transform = Transform3D(Basis(),Vector3(0,0.012,0))
			show()
		else:
			hide()
		return
	var normal: Vector3 = hit.normal
	var front := (-vehicle.global_basis.z).slide(normal)
	if front.length_squared() < 0.0001:
		hide()
		return
	show()
	global_transform = Transform3D(Basis.looking_at(front.normalized(), normal), hit.position + normal * 0.035)
	shade.albedo_color.a = opacity * clampf(1.0 - maxf(0.0, location.y - float(hit.position.y)) /
		(450.0 if sky_vehicle else 16.0), 0.15, 1.0)

