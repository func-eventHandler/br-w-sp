extends Node

## ImpactTimeOn and RestoreCamera use real milliseconds while physics runs at 0.1×.
const TARGETS := preload("res://roam/detonator_targets.json")
## Nuclear detonator targets moved into seamless world coordinates by tools/roam_merge.
const ROAM_TARGETS := preload("res://roam/detonator_targets_roam.json")
var age := 0.0
var duration := 5.0
var next_object := 0
var targets: Array = []
var hud
var arena
var driver
var camera: Camera3D
var letterbox: CanvasLayer
var started := false
var old_scale := 1.0
var old_volume := 0.0
var old_hud := true

static func activate(host: Node, world, combat, player, display, id: String, pos: Vector3) -> void:
	var previous := host.get_node_or_null("DetonatorEffect")
	if previous:
		host.remove_child(previous)
		previous.queue_free()
	var effect = load("res://roam/detonator.gd").new()
	effect.name = "DetonatorEffect"
	host.add_child(effect)
	effect.begin(world,combat,player,display,id,pos)

func begin(world,combat,player,display,id: String,pos: Vector3) -> void:
	arena = combat
	driver = player
	hud = display
	old_scale = Engine.time_scale
	old_volume = AudioServer.get_bus_volume_db(0)
	old_hud = hud.visible
	var authored: Array = TARGETS.data.get(id,[])
	if world.layout_id == "WorldRoam":
		authored = ROAM_TARGETS.data.get(id,authored)
	if id == "Detonator":
		for site: Dictionary in TARGETS.data.get(world.layout_id,[]):
			var xy: Array = site.at
			if pos.distance_squared_to(Vector3(xy[0],xy[1],xy[2])) < 9.0:
				authored = site.props
				break
	if not authored.is_empty():
		for row: Array in authored:
			for prop in world.props.get(row[0],[]):
				if is_instance_valid(prop) and arena.props.has(prop) and prop.global_position.distance_squared_to(Vector3(row[1],row[2],row[3])) < 0.04:
					targets.append(weakref(prop))
					break
	else:
		for prop in arena.props:
			if is_instance_valid(prop) and pos.distance_squared_to(prop.global_position) < 15625.0:
				targets.append(weakref(prop))
	var marker := id + "_Camera"
	if world.markers.has(marker):
		duration = 6.0
		camera = Camera3D.new()
		camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		camera.far = 2000
		camera.fov = 60
		add_child(camera)
		camera.global_transform = world.markers[marker][0]
		camera.make_current()
	hud.hide()
	letterbox = CanvasLayer.new()
	letterbox.layer = 5
	add_child(letterbox)
	for bottom in [false,true]:
		var bar := ColorRect.new()
		bar.color = Color.BLACK
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		letterbox.add_child(bar)
		bar.anchor_right = 1.0
		bar.anchor_top = 0.885 if bottom else 0.0
		bar.anchor_bottom = 1.0 if bottom else 0.115
	AudioServer.set_bus_volume_db(0,old_volume + linear_to_db(0.5))
	started = true

func _process(delta: float) -> void:
	if not started:
		return
	var elapsed := delta / maxf(Engine.time_scale,0.001)
	age += elapsed * (5.0 if Online.enabled else 1.0)
	var desired := 0.1 if age < 5.0 else old_scale
	var online = get_node_or_null("/root/Online")
	if not online or not online.enabled:
		Engine.time_scale = lerpf(Engine.time_scale,desired,1.0-pow(0.8,elapsed*32.0))
	while next_object < targets.size() and age >= 0.07*(next_object+1):
		var node = targets[next_object].get_ref()
		next_object += 1
		if is_instance_valid(node) and arena.props.has(node):
			arena.damage(node,10000,driver)
	if age >= duration and next_object == targets.size():
		queue_free()

func _exit_tree() -> void:
	if not started:
		return
	Engine.time_scale = old_scale
	AudioServer.set_bus_volume_db(0,old_volume)
	if is_instance_valid(hud):
		hud.visible = old_hud
	if is_instance_valid(camera) and is_instance_valid(driver) and driver.is_inside_tree() and is_instance_valid(driver.chase_camera):
		driver.chase_camera.make_current()
