extends Node3D
## BR5's flash prefabs use short, camera-facing flipbooks and sometimes a second
## layer of sparks. Keep one set of quads per muzzle and reuse it between shots.
const PRESETS := preload("res://race/br5hd/muzzle_effects.json")
var layers: Array[Dictionary] = []
var age := 0.0

func configure(preset: String) -> void:
	for rule: Dictionary in PRESETS.data.get(preset, []):
		var grid := Vector2i(int(rule.tiles[0]),int(rule.tiles[1]))
		var sparks := grid == Vector2i.ONE
		for i in (5 if sparks else 1):
			var quad := MeshInstance3D.new()
			quad.mesh = QuadMesh.new()
			quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var mat := StandardMaterial3D.new()
			mat.albedo_texture = load("res://race/br5hd/textures/"+str(rule.texture))
			mat.albedo_color = Color(rule.tint[0],rule.tint[1],rule.tint[2],rule.tint[3])
			mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
			mat.billboard_keep_scale = true
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			mat.uv1_scale = Vector3(1.0/grid.x,1.0/grid.y,1)
			quad.material_override = mat
			add_child(quad)
			layers.append({"mesh":quad,"material":mat,"grid":grid,"rule":rule,"sparks":sparks})
	hide()
	set_process(false)

func ignite() -> void:
	if layers.is_empty(): return
	age=0.0
	for layer in layers:
		var rule: Dictionary=layer.rule
		layer.life=randf_range(rule.life[0],rule.life[1])
		var speed:=randf_range(rule.speed[0],rule.speed[1])
		layer.velocity=(Vector3(randf_range(-0.45,0.45),randf_range(-0.45,0.45),-1).normalized() if layer.sparks else Vector3.FORWARD)*speed
		layer.mesh.scale=Vector3.ONE*maxf(0.01,randf_range(rule.size[0],rule.size[1]))
	show()
	set_process(true)
	_process(0)

func _process(delta: float) -> void:
	age+=delta
	var running:=false
	for layer in layers:
		var quad: MeshInstance3D=layer.mesh
		quad.visible=age<layer.life
		if not quad.visible: continue
		running=true
		var grid: Vector2i=layer.grid
		var frame:=mini(grid.x*grid.y-1,int((age/layer.life)*grid.x*grid.y))
		layer.material.uv1_offset=Vector3(float(frame%grid.x)/grid.x, floorf(float(frame)/grid.x)/grid.y,0)
		quad.position=layer.velocity*age
	if not running:
		hide()
		set_process(false)
