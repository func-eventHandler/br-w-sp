extends RefCounted

## Use the original windshield triangles and UVs, including chassis lean and damage poses.
static func install(rig: Node3D) -> void:
	var glass:=rig.find_child("ViceV80Glass",true,false) as MeshInstance3D
	if glass:
		var overlay:=ShaderMaterial.new()
		overlay.shader=preload("res://roam/pursuit/visor_lights.gdshader")
		glass.material_overlay=overlay
