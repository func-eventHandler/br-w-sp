extends Node

const Document:=preload("track_document.gd")
const MAX_BYTES:=2097152
var editor
var peers:={}
var avatars:={}
var votes:={}
var vote_until:=0
var host:=""
var revision:=0
var baseline:={}
var history:={}
var waiting:=false
var submitted:={}
var term:=0
var reconnecting:=false
var applying:=false
var subscribed:=""
var epoch:=""
var entered:=0
var heartbeat:=0
var last_presence:=0
var edited_until:=0
var previous_room:=""
var previous_label:=""
var previous_game: WeakRef
var together:=false
var last_play:=""
var ready_workspace:=false

func bind(owner_editor) -> void:
	editor=owner_editor
	Online.editor_packet.connect(receive)
	previous_room=Online.room_key
	previous_label=Online.location
	previous_game=Online.game_ref
	begin_membership()

func active() -> bool:
	return Online.enabled and Online.global_ready and not Online.party.is_empty()

func can_replace() -> bool:
	return Online.party.is_empty() or (active() and ready_workspace and host==Online.local_id)

func begin_membership() -> void:
	if not active(): return
	subscribed=Online.party.id
	entered=Time.get_ticks_msec()
	host=Online.local_id
	epoch=Crypto.new().generate_random_bytes(8).hex_encode()
	last_play=""
	revision=0
	baseline=editor.doc.data.duplicate(true)
	history={0:baseline}
	peers.clear()
	votes.clear()
	waiting=false
	ready_workspace=false
	Online.enter_location("editor-"+subscribed,"Track editor")
	for id in Online.party.members:
		if id!=Online.local_id: send(id,"join",{})
	update_controls()

func send(id: String,kind: String,data: Dictionary,reliable:=true) -> void:
	if not active() or id==Online.local_id or id not in Online.party.members: return
	var packet:=data.duplicate()
	packet.party=subscribed
	packet.epoch=epoch
	packet.term=term
	packet.host=host
	if reliable: Online.send("edit_"+kind,packet,id)
	else: Online.transport.send_global("edit_"+kind,packet,id)

func multicast(kind: String,data: Dictionary) -> void:
	for id in peers: send(id,kind,data)

func pack(doc: Dictionary) -> String:
	var bytes:=JSON.stringify(doc,"",true,true).to_utf8_buffer()
	if bytes.size()>MAX_BYTES: return ""
	var encoded:=Marshalls.raw_to_base64(bytes.compress(FileAccess.COMPRESSION_GZIP))
	return encoded if encoded.length()<=210000 else ""

func unpack(data: Dictionary) -> Dictionary:
	var text:=str(data.get("track",""))
	if text.is_empty() or text.length()>210000: return {}
	var raw:=Marshalls.base64_to_raw(text).decompress_dynamic(MAX_BYTES,FileAccess.COMPRESSION_GZIP)
	if raw.is_empty(): return {}
	var value=JSON.parse_string(raw.get_string_from_utf8())
	return value if Document.validate(value).is_empty() else {}

func snapshot(id: String,kind: String) -> void:
	var track:=pack(baseline)
	if track: send(id,kind,{"rev":revision,"age":Time.get_ticks_msec()-entered,"track":track})

func changed() -> void:
	if applying or not active() or not ready_workspace or waiting: return
	if editor.doc.data==baseline: return
	var encoded:=pack(editor.doc.data)
	if encoded.is_empty():
		editor.message("Track exceeds the party transfer limit.")
		apply_snapshot(baseline)
		return
	if host==Online.local_id: commit(editor.doc.data,encoded)
	else:
		waiting=true
		submitted=editor.doc.data.duplicate(true)
		send(host,"proposal",{"rev":revision,"track":encoded})

func commit(doc: Dictionary, encoded := "") -> void:
	revision+=1
	baseline=doc.duplicate(true)
	history[revision]=baseline
	history.erase(revision-12)
	if encoded.is_empty(): encoded=pack(baseline)
	multicast("snapshot",{"rev":revision,"track":encoded})

# Preserve independent field edits. Conflicting structural edits require a retry
# because waypoint and prop indices refer to positions in the earlier layout.
func merge_value(base,local,remote,conflict: Array):
	if base==local: return remote
	if base==remote or local==remote: return local
	if base is Dictionary and local is Dictionary and remote is Dictionary and base.keys().all(func(k):return local.has(k) and remote.has(k)):
		var result: Dictionary=remote.duplicate()
		for k in local:
			if not base.has(k) and not remote.has(k): result[k]=local[k]
			else: result[k]=merge_value(base.get(k),local[k],remote.get(k),conflict)
		return result
	if base is Array and local is Array and remote is Array and base.size()==local.size() and base.size()==remote.size():
		var result: Array=[]
		for i in local.size(): result.append(merge_value(base[i],local[i],remote[i],conflict))
		return result
	conflict.append(true)
	return remote

func apply_snapshot(doc: Dictionary) -> void:
	if editor.doc.data==doc: return
	applying=true
	editor.map.active_axis=-1
	editor.map.dragging=false
	editor.map.rectangle=false
	editor.map.preview_rows.clear()
	editor.doc.data=doc.duplicate(true)
	editor.doc.undo_stack.clear()
	editor.doc.redo_stack.clear()
	editor.select({})
	editor.updated()
	applying=false

func receive(id: String,kind: String,data: Dictionary) -> void:
	if not active() or data.get("party")!=subscribed or id not in Online.party.members: return
	var now:=Time.get_ticks_msec()
	if kind=="edit_leave":
		forget(id)
		return
	if kind=="edit_join":
		peers[id]=now
		if host==Online.local_id: snapshot(id,"welcome")
		return
	if kind=="edit_welcome":
		# An established workspace wins over a new arrival. Simultaneous
		# invitations converge on driver ID when their ages are indistinguishable.
		var senior:bool=int(data.get("age",0))>now-entered+200
		if id!=host and not senior and (ready_workspace or id>Online.local_id): return
		var doc:=unpack(data)
		if doc.is_empty(): return
		host=id
		epoch=data.epoch
		revision=int(data.rev)
		baseline=doc
		history={revision:baseline}
		peers[id]=now
		ready_workspace=true
		term=int(data.get("term",0))
		waiting=false
		apply_snapshot(doc)
		send(host,"tile_refresh",{})
		update_controls()
		return
	if data.get("epoch")!=epoch:
		if kind=="edit_presence" and not peers.has(id): send(id,"join",{})
		return
	peers[id]=now
	var remote_term:=int(data.get("term",0))
	if remote_term<term: return
	if id==data.get("host") and (remote_term>term or (remote_term==term and host!=id and id<host)):
		term=remote_term
		host=id
		waiting=false
		ready_workspace=false
		send(id,"refresh",{})
		update_controls()
	if kind.begins_with("edit_tile_"):
		editor.tile_sessions.receive(id,kind.trim_prefix("edit_tile_"),data)
		return
	match kind:
		"edit_presence":
			show_peer(id,data)
			if id==host:
				votes=data.get("votes",{})
				if int(data.rev)>revision and not waiting: send(host,"refresh",{})
			update_controls()
		"edit_refresh": if host==Online.local_id: snapshot(id,"snapshot")
		"edit_proposal":
			if host!=Online.local_id: return
			var proposal:=unpack(data)
			var base:int=int(data.get("rev",-1))
			if proposal.is_empty() or not history.has(base):
				snapshot(id,"reject")
				return
			var conflict: Array=[]
			var merged=merge_value(history[base],proposal,baseline,conflict)
			if not conflict.is_empty() or not Document.validate(merged).is_empty() or not editor.tile_sessions.compatible(merged):
				snapshot(id,"reject")
				return
			apply_snapshot(merged)
			commit(merged)
			send(id,"ack",{"rev":revision})
		"edit_snapshot","edit_reject":
			if id!=host or (ready_workspace and int(data.rev)<revision): return
			var doc:=unpack(data)
			if doc.is_empty(): return
			var deferred_edits: Dictionary={}
			if waiting and not submitted.is_empty() and editor.doc.data!=submitted:
				var conflicts: Array=[]
				deferred_edits=merge_value(submitted,editor.doc.data,doc,conflicts)
				if not conflicts.is_empty() or not Document.validate(deferred_edits).is_empty():
					deferred_edits={}
					editor.message("A concurrent edit changed the same object. The shared version is displayed.")
			revision=int(data.rev)
			baseline=doc
			ready_workspace=true
			history={revision:baseline}
			apply_snapshot(deferred_edits if not deferred_edits.is_empty() else doc)
			update_controls()
			if kind=="edit_reject":
				waiting=false
				editor.message("Another driver changed this selection. The current version is displayed.")
		"edit_ack":
			if id==host:
				waiting=false
				submitted.clear()
				changed()
		"edit_vote":
			if host==Online.local_id: count_vote(id)
		"edit_play":
			if id==host: launch(data)

func vote() -> void:
	if not active() or waiting or peers.is_empty(): return
	if host==Online.local_id: count_vote(Online.local_id)
	else: send(host,"vote",{})

func count_vote(id: String) -> void:
	if votes.has(id) or together or not editor.tile_sessions.rooms.is_empty(): return
	if not Document.validate_race(editor.doc.data).is_empty():
		editor.message("Place a driveable route before voting.")
		return
	votes[id]=true
	vote_until=Time.get_ticks_msec()+10000
	if votes.size()==peers.size()+1:
		var members:=peers.keys()
		members.push_front(Online.local_id)
		var packet:={"members":members,"key":Crypto.new().generate_random_bytes(12).hex_encode(),"track":pack(baseline)}
		multicast("play",packet)
		launch(packet)
	update_controls()

func launch(data: Dictionary) -> void:
	var doc:=unpack(data)
	if doc.is_empty() or last_play==data.key or Online.local_id not in data.members: return
	if is_instance_valid(editor.race): editor.end_test()
	votes.clear()
	last_play=data.key
	together=true
	apply_snapshot(doc)
	Online.races.reset()
	Online.races.current={"key":data.key,"members":data.members,"title":str(doc.event.Title),"issued":Time.get_ticks_msec()}
	editor.playtest(false,true)

func return_from_test() -> void:
	if together:
		together=false
		Online.races.reset()
		Online.game_ref=previous_game
		if active(): Online.enter_location("editor-"+subscribed,"Track editor")
	update_controls()

func update_controls() -> void:
	for i in [0,1,2,6,9]: editor.file_menu.get_popup().set_item_disabled(i,not can_replace())
	editor.play_menu.text="Voted (%d/%d)" % [votes.size(),peers.size()+1] if not votes.is_empty() else "Play ▾"

func show_peer(id: String,data: Dictionary) -> void:
	if not data.get("eye") is Vector3 or not data.eye.is_finite(): return
	if not avatars.has(id):
		var label:=Label3D.new()
		label.billboard=BaseMaterial3D.BILLBOARD_ENABLED
		label.fixed_size=true
		label.no_depth_test=true
		label.font_size=17
		label.pixel_size=0.0012
		label.outline_render_priority=126
		label.render_priority=127
		editor.map.viewport3d.add_child(label)
		var line:=MeshInstance3D.new()
		line.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		editor.map.viewport3d.add_child(line)
		avatars[id]=[label,line]
	var label: Label3D=avatars[id][0]
	var inside=is_instance_valid(editor.tile_workspace)
	var tile_id:=str(data.get("tile",""))
	var same:bool=inside and editor.tile_workspace.uid==tile_id
	var scope:Node=editor.tile_workspace.view.viewport3d if same else editor.map.viewport3d
	var coordinate:Transform3D=editor.tile_pose(tile_id).affine_inverse() if same else Transform3D.IDENTITY
	for node in avatars[id]:
		if node.get_parent()!=scope: node.reparent(scope,false)
	label.position=coordinate*data.eye
	var playing:bool=data.get("playing",false)
	label.text=Online.label(id)+("\nIn playtest" if playing else ("\nEditing tile" if tile_id!="" else ""))
	label.modulate=Color.SILVER if playing else Color.WHITE
	var line: MeshInstance3D=avatars[id][1]
	line.visible=not playing and data.get("point") is Vector3
	if line.visible:
		var target:Vector3=data.detail if same and data.get("detail") is Vector3 else data.point
		var mesh:=ImmediateMesh.new()
		var mat:=StandardMaterial3D.new()
		mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.no_depth_test=true
		mat.albedo_color=Color(0.55,0.87,1,0.48)
		mesh.surface_begin(Mesh.PRIMITIVE_LINES,mat)
		mesh.surface_add_vertex(coordinate*data.eye)
		mesh.surface_add_vertex(coordinate*target)
		if same: draw_tile_focus(mesh,editor.tile_workspace,data,coordinate*target)
		mesh.surface_end()
		line.mesh=mesh

func draw_tile_focus(mesh: ImmediateMesh,studio,data: Dictionary,at: Vector3) -> void:
	var radius:=clampf(float(data.get("brush_radius",0)),0,125)
	if radius>0:
		for i in 32:
			for j in [i,i+1]:
				var angle:=TAU*float(j)/32
				mesh.surface_add_vertex(at+Vector3(cos(angle),0,sin(angle))*radius)
		return
	var piece=studio.view.pieces.get(str(data.get("piece","")))
	var pose=data.get("piece_pose")
	if not is_instance_valid(piece) or not pose is Transform3D or not pose.is_finite():return
	var bounds:AABB=piece.get_aabb()
	for i in 8:
		for bit in [1,2,4]:
			if i&bit:continue
			mesh.surface_add_vertex(pose*bounds.get_endpoint(i))
			mesh.surface_add_vertex(pose*bounds.get_endpoint(i^bit))

func forget(id: String) -> void:
	peers.erase(id)
	votes.clear()
	if avatars.has(id):
		for node in avatars[id]: node.queue_free()
		avatars.erase(id)
	if host==id:
		var ids:=peers.keys()
		ids.append(Online.local_id)
		ids.sort()
		host=ids.front()
		term+=1
		history={revision:baseline}
		waiting=false
		ready_workspace=true
	editor.tile_sessions.forget(id)
	update_controls()

func _process(_dt: float) -> void:
	if not active():
		if Online.party.is_empty() and not subscribed.is_empty():
			editor.tile_sessions.go_offline()
			subscribed=""
			for id in avatars.keys():
				for node in avatars[id]: node.queue_free()
			avatars.clear()
			peers.clear()
			votes.clear()
			if Online.enabled and Online.room_key.begins_with("editor-"): Online.enter_location(previous_room,previous_label)
			update_controls()
		if Online.enabled and not subscribed.is_empty() and not reconnecting:
			reconnecting=true
			update_controls()
		return
	if reconnecting:
		reconnecting=false
		editor.tile_sessions.reconnect()
		for id in peers: peers[id]=Time.get_ticks_msec()
		if host!=Online.local_id:
			send(host,"refresh",{})
			send(host,"tile_refresh",{})
			if is_instance_valid(editor.tile_workspace): send(host,"tile_join",{"uid":editor.tile_workspace.uid})
		update_controls()
	if subscribed!=Online.party.id: begin_membership()
	var now:=Time.get_ticks_msec()
	if now-entered>1200 and not ready_workspace and host==Online.local_id:
		ready_workspace=true
		update_controls()
	if now<heartbeat: return
	heartbeat=now+250
	if host==Online.local_id and vote_until<=now and not votes.is_empty():
		votes.clear()
		update_controls()
	for id in peers.keys():
		if id not in Online.party.members or now-int(peers[id])>10000: forget(id)
	var packet:={"eye":editor.map.camera.position,"playing":is_instance_valid(editor.race),"rev":revision,"votes":votes}
	if is_instance_valid(editor.tile_workspace):
		var studio=editor.tile_workspace
		var pose:Transform3D=editor.tile_pose(studio.uid)
		packet.eye=pose*studio.view.camera.position
		packet.tile=studio.uid
		packet.point=pose.origin
		var piece=studio.view.pieces.get(studio.selected)
		if studio.mode in ["Raise","Lower"] and studio.view.hit_surface:
			packet.detail=pose*studio.view.surface_point
			packet.brush_radius=studio.radius.value
		elif is_instance_valid(piece):
			packet.detail=pose*piece.position
			packet.piece=studio.selected
			packet.piece_pose=piece.transform
		else:packet.detail=pose*studio.view.surface_point
	elif editor.map.active_axis>=0 or editor.map.dragging or edited_until>now:
		packet.point=editor.map.pivot+editor.map.group_delta if editor.map.active_axis>=0 else editor.map.hover_point
	for id in Online.party.members:
		if id!=Online.local_id and (peers.has(id) or now-last_presence>3000): send(id,"presence",packet,false)
	if now-last_presence>3000: last_presence=now

func _exit_tree() -> void:
	if active():
		multicast("leave",{})
		Online.races.reset()
		Online.game_ref=previous_game
		if Online.room_key.begins_with("editor-") or together: Online.enter_location(previous_room,previous_label)
