extends Node3D
## Seamless world only. The City south pier is 40 m wide but the Desert causeway it runs into
## is 22 m wide, so the pier's outer lanes used to end in a drop into the sea. Two concrete
## barriers taper the pier into the causeway. Heights follow the ramp in merge_roam.py.

const Kit := preload("res://roam/casino/mesh_kit.gd")
const SHADER := preload("res://roam/casino/casino.gdshader")
const RAMP_Z := Vector2(-700.0, 470.0)
const RAMP_Y := Vector2(28.6, 93.1)
const START_Z := -222.0                 # where the taper leaves the pier's own barriers
const JOIN_Z := -176.4                  # where the pier deck meets the causeway deck
const PIER := Vector2(1402.4, 1442.4)   # pier deck edges (x)
const CAUSEWAY := Vector2(1411.6, 1433.1)
const HEIGHT := 1.3
const THICK := 0.9

static func deck(z: float) -> float:
	var t := clampf((z - RAMP_Z.x) / (RAMP_Z.y - RAMP_Z.x), 0.0, 1.0)
	t = t * t * (3.0 - 2.0 * t)
	return RAMP_Y.x + (RAMP_Y.y - RAMP_Y.x) * t

func setup(world) -> void:
	name = "BridgePatch"
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter("atlas", load("res://worlds/textures/WorldStreet_Texture.png"))
	material.set_shader_parameter("night", world.night)
	var kit := Kit.new()
	kit.paint(Color(0.86, 0.84, 0.8), Kit.CONCRETE, 0.0, 6.0)
	_barrier(kit, PIER.x, CAUSEWAY.x, 1.0)
	_barrier(kit, PIER.y, CAUSEWAY.y, -1.0)
	var mesh := kit.commit()
	var view := MeshInstance3D.new()
	view.mesh = mesh
	view.material_override = material
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(view)
	var body := StaticBody3D.new()
	body.set_collision_layer_value(18, true)
	view.add_child(body)
	var shape := mesh.create_trimesh_shape()
	shape.backface_collision = true
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)

## A wall from the pier edge at START_Z to the causeway edge at JOIN_Z, in short segments so
## its base follows the deck. `inward` is +1 for the west wall and -1 for the east wall.
func _barrier(k, x0: float, x1: float, inward: float) -> void:
	var steps := 8
	for i in steps:
		var a := float(i) / steps
		var b := float(i + 1) / steps
		var za := lerpf(START_Z, JOIN_Z + 1.0, a)
		var zb := lerpf(START_Z, JOIN_Z + 1.0, b)
		var xa := lerpf(x0, x1, a)
		var xb := lerpf(x0, x1, b)
		var ya := deck(za) + HEIGHT
		var yb := deck(zb) + HEIGHT
		var bottom := minf(deck(za), deck(zb)) - 0.6
		k.prism([Vector3(xa, ya, za), Vector3(xa + inward * THICK, ya, za),
			Vector3(xb + inward * THICK, yb, zb), Vector3(xb, yb, zb)], bottom)
