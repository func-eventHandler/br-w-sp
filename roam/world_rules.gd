extends Node
## Seamless world only: the two limits that replace the regions' invisible walls.
##
## * Shore: cars and boats share one physics model, so either can drive on the sea surface or
##   on land. A car that touches the sea, or a boat that touches anything but the sea, is put
##   back where it last stood on its own side and bounced off, like hitting a wall.
## * Bounds: nobody leaves the rectangle around the map (land plus a strip of open sea).
## * Locked regions: the toll gates still block the roads, but boats and helicopters can reach
##   a region before the story opens it. Setting foot on its land (or flying over it) brings
##   the maximum wanted level, held for as long as you stay, and its progress markers are off
##   (see locations.gd). The open sea and the casino island belong to no region.
##
## The regions' InvisibleWall meshes keep their geometry but lose their collision here; races
## and the per-region hubs still build them normally.

## Land extent of the merged world (all Roam*.glb geometry except sea) plus open water around it.
const BOUNDS := Rect2(-2797.0, -6716.0, 7622.0, 9453.0)
const PROBE_UP := 1.5
const PROBE_DOWN := 4.0
## Share of the speed into the shore or edge that comes back out.
const BOUNCE := 0.3
## A jump this long in one frame is a teleport or respawn, not driving.
const TELEPORT := 40.0
## How often the locked-region check runs, and how far down it looks for land under a helicopter.
const TRESPASS_EVERY := 0.25
const AIR_PROBE := 400.0
## The casino island is open from the start even though it sits in the Desert's part of the sea.
const CASINO_RADIUS := 450.0
const RoamSpace := preload("res://worlds/roam_space.gd")
const Casino := preload("res://roam/casino/casino.gd")

var roam
var last_good := Vector3.INF
var _driver_id := 0
var _water_cache := {}
## The locked region the player is trespassing in, or "".
var trespassing := ""
var _trespass_wait := 0.0

func setup(hub, world) -> void:
	roam = hub
	process_physics_priority = 100      # after the vehicle has moved this frame
	var opened := 0
	for mi: MeshInstance3D in world.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh and "InvisibleWall" in str(mi.mesh.resource_name):
			for body in mi.find_children("*", "StaticBody3D", false, false):
				body.queue_free()
				opened += 1
	print_verbose("world rules: removed %d invisible wall bodies" % opened)

func _physics_process(delta: float) -> void:
	var car = roam.car
	if not is_instance_valid(car) or roam.switching_vehicle or not car.is_physics_processing():
		last_good = Vector3.INF
		return
	_trespass_wait -= delta
	if _trespass_wait <= 0.0:
		_trespass_wait = TRESPASS_EVERY
		_check_trespass(car)
	if car.get_instance_id() != _driver_id:
		_driver_id = car.get_instance_id()     # switched vehicle: start afresh
		last_good = Vector3.INF
	var at: Vector3 = car.global_position
	if last_good != Vector3.INF and at.distance_squared_to(last_good) > TELEPORT * TELEPORT:
		last_good = Vector3.INF                 # teleported or respawned: no wall to bounce off
	var flat := Vector2(at.x, at.z)
	if not BOUNDS.has_point(flat):
		_push_back(car, at)
		return
	if str(Campaign.state.body) == "Helicopter":
		last_good = at
		return
	var water = _surface(car, at)
	if water == null:
		return                          # airborne: decide when it lands
	var boat := str(Campaign.state.body) == "Boat"
	if water == boat:
		last_good = at
	else:
		_push_back(car, at)

## The locked region at `at`, or "" when it is open, on the open sea, on the casino island or in
## Sunshine City.
static func locked_region(at: Vector3) -> String:
	if Casino.neutral(at, CASINO_RADIUS):
		return ""
	var region := RoamSpace.region_at(at)
	return "" if Campaign.region_open(region) else region

func _check_trespass(car) -> void:
	var at: Vector3 = car.global_position
	var region := locked_region(at)
	if region != "":
		var body := str(Campaign.state.body)
		# boats stay on the sea; helicopters count once they are over the region's land
		if body == "Boat" or (body == "Helicopter" and _surface(car, at, AIR_PROBE) != false):
			region = ""
	if region != trespassing:
		trespassing = region
		if region != "":
			var key: String = Campaign.REGION_KEYS.get(region, "")
			roam.hud.notice("RESTRICTED AREA.  " + Campaign.text_for(key + "Requirements", "Complete the preceding mission first."))
	if trespassing == "" or not roam.pursuit:
		return
	var pursuit = roam.pursuit
	if pursuit.event_active() or not pursuit.eligible(pursuit.local_key()):
		return
	# maximum heat, and the police never lose track while you stay
	pursuit.credit(car, 1000000)
	var chase: Dictionary = pursuit.cases.get(pursuit.local_key(), {})
	if not chase.is_empty():
		chase.hidden = 0.0
		chase.last = at

## true on the sea, false on land, null with nothing under the vehicle (within `reach` metres).
func _surface(car, at: Vector3, reach := PROBE_DOWN):
	var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP * PROBE_UP, at + Vector3.DOWN * reach)
	query.exclude = [car.get_rid()]
	var hit: Dictionary = car.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return null
	var body: Object = hit.collider
	var key := body.get_instance_id()
	if not _water_cache.has(key):
		var owner_mesh := (body as Node).get_parent() as MeshInstance3D if body is Node else null
		_water_cache[key] = owner_mesh != null and owner_mesh.mesh != null and str(owner_mesh.mesh.resource_name).ends_with("Sea")
	return _water_cache[key]

func _push_back(car, at: Vector3) -> void:
	if last_good == Vector3.INF:
		return
	var back := Vector3(last_good.x - at.x, 0.0, last_good.z - at.z)
	if back.length_squared() < 0.0001:
		back = -Vector3(car.velocity.x, 0.0, car.velocity.z)
	back = back.normalized()
	car.global_position = last_good
	var into: float = car.velocity.dot(back)
	if into < 0.0:
		car.velocity -= back * into * (1.0 + BOUNCE)
	if "speed_mps" in car:
		car.speed_mps = car.velocity.dot(-car.global_basis.z)
