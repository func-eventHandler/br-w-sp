extends AudioStreamPlayer3D

## [PS] Sound.UpdateSurroundSound keeps full volume inside the near radius,
## then linearly reduces amplitude to zero at the far radius. Godot pans the
## result using the current 3D listener's orientation.
var near_radius := 20.0
var far_radius := 200.0
var gain_db := -6.0
var follow_anchor: WeakRef
var local_offset := Vector3.ZERO

func _init() -> void:
	attenuation_model = ATTENUATION_DISABLED
	max_distance = 0.0
	bus = &"Effects"
	set_process(false)
	finished.connect(func(): set_process(false))

func start(sample: AudioStream, at: Vector3, gain: float, near_m: float, far_m: float, moving_anchor: Node3D=null, offset_seconds := 0.0) -> void:
	follow_anchor = weakref(moving_anchor) if moving_anchor else null
	local_offset = moving_anchor.to_local(at) if moving_anchor else Vector3.ZERO
	global_position = at
	gain_db = gain
	near_radius = near_m
	far_radius = far_m
	stream = sample
	update_listener()
	play(offset_seconds)
	set_process(true)

func _process(_delta: float) -> void:
	if not playing:
		set_process(false)
		return
	update_listener()

func update_listener() -> void:
	if follow_anchor:
		var anchor := follow_anchor.get_ref() as Node3D
		if anchor:
			global_position = anchor.to_global(local_offset)
		else:
			follow_anchor = null
	var listener := get_viewport().get_camera_3d()
	if listener:
		var distance := global_position.distance_to(listener.global_position)
		var amplitude := 1.0 - clampf(inverse_lerp(near_radius,far_radius,distance),0.0,1.0)
		volume_db = gain_db + linear_to_db(maxf(0.00001,amplitude))
	else:
		volume_db = gain_db
