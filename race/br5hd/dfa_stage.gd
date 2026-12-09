extends RefCounted

static func separate(missile: Node3D, arena: Node3D) -> void:
	var casing:=MeshInstance3D.new()
	var pod:=CylinderMesh.new()
	pod.top_radius=0.16
	pod.bottom_radius=0.22
	pod.height=0.38
	var metal:=StandardMaterial3D.new()
	metal.albedo_color=Color("#354853")
	metal.metallic=0.75
	pod.material=metal
	casing.mesh=pod
	casing.layers=1 << (preload("res://race/br5hd/missile_feed.gd").HULL_LAYER-1)
	casing.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	arena.add_child(casing)
	casing.global_transform=missile.global_transform.translated_local(Vector3.BACK*0.55).rotated_local(Vector3.RIGHT,PI/2)
	casing.reset_physics_interpolation()
	var drift:=casing.create_tween()
	drift.tween_property(casing,"position",casing.position+Vector3.DOWN*4.0,1.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	drift.tween_callback(casing.queue_free)
	var flame:=MeshInstance3D.new()
	var plume:=CylinderMesh.new()
	plume.top_radius=0
	plume.bottom_radius=0.23
	plume.height=2.2
	var light:=StandardMaterial3D.new()
	light.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	light.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	light.blend_mode=BaseMaterial3D.BLEND_MODE_ADD
	light.albedo_color=Color(0.35,0.83,1.0,0.95)
	plume.material=light
	flame.mesh=plume
	flame.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	missile.add_child(flame)
	flame.rotation.x=PI/2
	flame.position.z=1.5
