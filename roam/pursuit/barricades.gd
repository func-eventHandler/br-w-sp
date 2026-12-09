extends RefCounted

const Layout := preload("res://roam/pursuit/roadblock_layout.gd")
const Turret := preload("res://race/br5hd/deployed_turret.gd")
const LIMIT := 32
var serial := 0
var entries := {}
var world
var arena
var net

func bind(hub) -> void:
	world=hub.world
	arena=hub.arena
	net=hub.traffic.world_sync

func deploy(owner: String, kind: String, pose: Transform3D) -> void:
	serial+=1
	create(serial,owner,kind,pose,false)

func create(id: int, owner: String, kind: String, pose: Transform3D, replica: bool):
	var board
	if kind==Layout.TURRET:
		board=Turret.new()
		board.deploy(arena,null,kind,pose.origin,replica,arena.pursuit.driver.bind(owner))
		board.health=30.0
		board.global_transform=pose
		board.reset_physics_interpolation()
		preload("res://roam/pursuit/spawn_visibility.gd").limit_draw_distance(board,world.draw_distance)
		board.set_meta("pursuit_turret",true)
		board.set_meta("prop_options",{"health":board.health,"material":"metal"})
	elif kind in [Layout.SIGN,Layout.BARREL]:
		# This barrel is the weak point for the whole formation. Only this
		# instance receives the larger blast, including the surrounding props.
		var overrides: Dictionary={"explosion_damage":730.0,"explosion_radius":22.0} if kind==Layout.BARREL else {}
		board=world._add_prop(kind,pose,overrides,false)
	else: return null
	if not board: return null
	board.set_meta("pursuit_prop",true)
	arena.register_props({kind:[board]})
	var key:="roadblock/%s/%d"%[net.master if net else "local",id]
	if net: net.register_runtime_prop(key,board)
	# Keep the deployed board in the world even if its cruiser gets wrecked.
	entries[id]={"board":board,"kind":kind,"owner":owner,"at":pose.origin,"dead_age":0.0}
	board.tree_exiting.connect(func():
		if is_instance_valid(arena): arena.props.erase(board),CONNECT_ONE_SHOT)
	return board

func erase(id: int) -> void:
	var entry: Dictionary=entries[id]
	entries.erase(id)
	if is_instance_valid(entry.board) and not entry.board.is_queued_for_deletion():
		entry.board.hide()
		entry.board.queue_free()

func clear() -> void:
	for id in entries.keys(): erase(id)

func advance(director, delta: float) -> void:
	for id in entries.keys():
		var entry: Dictionary=entries[id]
		var suspect=director.driver(entry.owner)
		if not director.cases.has(entry.owner) or not is_instance_valid(suspect) or suspect.global_position.distance_squared_to(entry.at)>550.0*550.0:
			erase(id)
		elif not is_instance_valid(entry.board) or entry.board.is_queued_for_deletion():
			# Briefly retain a destruction record. A guest that streamed in late
			# can distinguish a smashed board from a roadblock leaving interest.
			entry.dead_age+=delta
			if entry.dead_age>2.0: erase(id)

func snapshot(peer: String, at: Vector3, eye: Vector3, radius_sq: float) -> Array:
	var rows: Array=[]
	for id in entries:
		var entry: Dictionary=entries[id]
		if peer!=entry.owner and minf(at.distance_squared_to(entry.at),eye.distance_squared_to(entry.at))>radius_sq: continue
		var board=entry.board
		if not is_instance_valid(board) or not arena.props.has(board):
			rows.append([id])
			continue
		var row: Array=[id,board.global_transform,arena.props[board].health,entry.kind,entry.owner,[]]
		if entry.kind==Layout.TURRET: row[5]=[board.ammo,-board.aim.global_basis.z.normalized()]
		elif board is RigidBody3D and not board.sleeping: row[5]=[board.linear_velocity,board.angular_velocity]
		rows.append(row)
	return rows

func apply(rows: Array) -> void:
	var seen:={}
	for row in rows.slice(0,LIMIT):
		if not row is Array or row.size() not in [1,3,5,6]: continue
		var id:=int(row[0])
		seen[id]=true
		var board=entries[id].board if entries.has(id) else null
		if row.size()==1:
			if is_instance_valid(board) and arena.props.has(board):
				net.apply_confirmed_destruction(board)
			continue
		var pose=row[1]
		if not pose is Transform3D or not pose.is_finite() or not is_finite(float(row[2])): continue
		var kind: String=str(row[3]) if row.size()==6 else Layout.SIGN
		var owner: String=str(row[4]) if row.size()==6 else ""
		if not is_instance_valid(board):
			board=create(id,owner,kind,pose,true)
			if not board: continue
		if not arena.props.has(board): continue
		arena.props[board].health=row[2]
		if not board.global_transform.is_equal_approx(pose):
			board.health=30.0
		board.global_transform=pose
		var motion: Array=row[5] if row.size()==6 and row[5] is Array else row.slice(3) if row.size()==5 else []
		if kind==Layout.TURRET and motion.size()==2 and motion[1] is Vector3:
			board.present_rounds(clampi(int(motion[0]),0,board.spec.ammo),motion[1])
		elif board is RigidBody3D:
			if motion.size()==2 and motion[0] is Vector3 and motion[1] is Vector3 and motion[0].is_finite() and motion[1].is_finite():
				board.linear_velocity=motion[0]
				board.angular_velocity=motion[1]
			elif not board.sleeping:
				board.sleeping=true
	for id in entries.keys():
		if not seen.has(id): erase(id)
