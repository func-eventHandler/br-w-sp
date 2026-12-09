extends Node3D

## The exported sky atlases bake each cloud at a different bearing around a common pivot.
## Keep the skyline and sun fixed while the cloud layer drifts around that pivot.
const CALM_RATE := 0.009
var world
var backdrop: MeshInstance3D
var previous_weather := 0.0

func configure(sky: Node3D, owner_world: Node, pieces: Array[Node]) -> void:
	world = owner_world
	sky.add_child(self)
	for node: MeshInstance3D in pieces:
		var id := node.mesh.resource_name
		var suffix := id.get_slice("Cloud",id.get_slice_count("Cloud")-1)
		if suffix != id and (suffix.is_valid_int() or suffix in ["D","E"] or suffix.trim_prefix("D").trim_prefix("E").is_valid_int()):
			var pose := node.transform
			var ancestor := node.get_parent()
			while ancestor != sky:
				pose = ancestor.transform * pose
				ancestor = ancestor.get_parent()
			var sky_owner := node.owner
			node.owner = null
			node.reparent(self,false)
			node.transform = pose
			if sky_owner and sky_owner.is_ancestor_of(node): node.owner = sky_owner
		elif id.ends_with("Opaque") or (not backdrop and node.get_surface_override_material(0) is ShaderMaterial and node.get_surface_override_material(0).get_shader_parameter("opaque")):
			backdrop = node

func _process(delta: float) -> void:
	var weather: float = world.orbital_weather
	rotation.y = wrapf(rotation.y + CALM_RATE * lerpf(1.0,25.0,weather)*delta,-PI,PI)
	if not is_instance_valid(backdrop) or (weather==0.0 and previous_weather==0.0): return
	previous_weather = weather
	# Night skies with no separate clouds still acquire fast-moving high-altitude vapour.
	for i in backdrop.mesh.get_surface_count():
		var mat = backdrop.get_active_material(i)
		if mat is ShaderMaterial:
			mat.set_shader_parameter("storm_strength",weather)
			mat.set_shader_parameter("cloud_angle",rotation.y)
