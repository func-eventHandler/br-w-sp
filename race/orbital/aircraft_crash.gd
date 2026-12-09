extends RefCounted

const FALLING_HEALTH_FRACTION := 0.5
var smoke: CPUParticles3D

static func pose_at(initial: Transform3D, velocity: Vector3, seconds: float, fixed_wing: bool) -> Transform3D:
	var travel := velocity.limit_length(75.0)*seconds + Vector3.DOWN*18.0*seconds*seconds
	var tumble := Basis(Vector3.FORWARD,seconds*2.3)*Basis(Vector3.RIGHT,-minf(seconds*0.55,1.3)) if fixed_wing else Basis(Vector3.UP,seconds*5.5)*Basis(Vector3.FORWARD,minf(1.0,seconds*0.6))
	return Transform3D(initial.basis*tumble,initial.origin+travel)

func start_smoke(visual, arena: Node3D, fixed_wing: bool) -> void:
	if is_instance_valid(smoke): return
	# World parenting lets the last puffs outlive the hull at impact.
	smoke = visual.effects._particles("Smoke_Texture.png",65,2.1,3.8,arena)
	move_smoke(visual,fixed_wing)
	smoke.gravity = Vector3.UP*2.5
	smoke.color = Color(0.23,0.24,0.25,0.86)
	smoke.emitting = true

func move_smoke(visual: Node3D, fixed_wing: bool) -> void:
	if is_instance_valid(smoke):
		smoke.global_position = visual.to_global(Vector3(2.4,0.2,0.6) if fixed_wing else Vector3(0,1.1,0.6))

func end_smoke() -> void:
	if not is_instance_valid(smoke): return
	smoke.emitting = false
	if smoke.is_inside_tree() and not smoke.is_queued_for_deletion():
		smoke.create_tween().tween_callback(smoke.queue_free).set_delay(smoke.lifetime+0.1)
	smoke = null

static func burst(arena, at: Vector3, flank: Vector3, heading: Vector3, source: Node = null, wreck: Node = null) -> void:
	# Replicas present the same bursts. Only the flight owner resolves the impact.
	if is_instance_valid(source):
		arena.explode(at,{"inner_radius":12.0,"outer_radius":28.0,"blast_damage":1800.0,"exclude_wreck":wreck},source,"ExplosionLarge_SFX")
	else:
		arena.show_explosion(at,28.0,"ExplosionLarge_SFX")
	var secondary=arena.create_tween()
	for displacement: Vector3 in [flank*3.0+Vector3.UP,-heading*4.0+Vector3.UP*2]:
		secondary.tween_interval(0.13)
		secondary.tween_callback(arena.show_explosion.bind(at+displacement,19.0,""))
