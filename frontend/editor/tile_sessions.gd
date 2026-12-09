extends RefCounted

const Recipe:=preload("res://worlds/tile_edit/recipe.gd")
var editor
var party
var rooms:Dictionary={}
var pending:=""
var pending_leaves:Dictionary={}

func my_id() -> String:
	return Online.local_id if party.active() else "local"

func request(kind: String,data: Dictionary) -> void:
	if not Online.party.is_empty() and not party.active():
		editor.tile_message("Tile editing will resume when the party reconnects.")
		return
	if not party.active() or party.host==Online.local_id: handle(my_id(),kind,data)
	else: party.send(party.host,"tile_"+kind,data)

func join(uid: String) -> void:
	if not Online.party.is_empty() and (not party.active() or not party.ready_workspace or party.waiting):
		editor.message("Waiting for the shared track to synchronize.")
		return
	pending_leaves.erase(uid)
	pending=uid
	request("join",{"uid":uid})

func submit(uid: String,patch: Dictionary) -> void:
	if patch.is_empty() or not rooms.has(uid):return
	var previous:={}
	for k in patch:previous[k]=rooms[uid].edits.get(k)
	request("op",{"uid":uid,"patch":patch,"previous":previous})

func leave(uid: String) -> void:
	pending=""
	if not Online.party.is_empty() and not party.active():
		pending_leaves[uid]=true
	else: request("leave",{"uid":uid})

func reconnect() -> void:
	for uid in pending_leaves:request("leave",{"uid":uid})
	pending_leaves.clear()

func broadcast(kind: String,data: Dictionary) -> void:
	if party.active(): party.multicast("tile_"+kind,data)

func sync(id: String) -> void:
	if party.host!=Online.local_id: return
	for uid in rooms: party.send(id,"tile_state",{"uid":uid,"room":rooms[uid]})

func receive(id: String,kind: String,data: Dictionary) -> void:
	var uid=str(data.get("uid",""))
	if kind=="refresh":
		sync(id)
	elif kind in ["join","leave","op"]:
		if party.host==Online.local_id: handle(id,kind,data)
	elif id==party.host:
		if kind=="state" and editor.doc.find_tile(uid)>=0:
			var room=data.get("room")
			if not room is Dictionary or not room.get("members") is Dictionary or not Recipe.CATALOG.data.tiles.has(room.get("base","")) or not Recipe.valid(room.get("edits"),room.base): return
			rooms[uid]=room.duplicate(true)
			present(uid)
		elif kind=="patch" and rooms.has(uid):
			var room:Dictionary=rooms[uid]
			if int(data.rev)!=int(room.rev)+1:
				party.send(id,"tile_refresh",{})
				return
			var edits:=Recipe.apply(room.edits,data.patch)
			if not Recipe.valid(edits,room.base): return
			room.rev=data.rev
			room.edits=edits
			present(uid)
		elif kind=="end":
			rooms.erase(uid)
			editor.message("Tile editing finished. The shared track has been updated.")
		elif kind=="error":
			if uid==pending: pending=""
			editor.tile_message(str(data.get("message","Tile edit could not be applied.")))

func error_for(id: String,uid: String,message: String) -> void:
	if id==my_id(): editor.tile_message(message)
	else: party.send(id,"tile_error",{"uid":uid,"message":message})

func handle(id: String,kind: String,data: Dictionary) -> void:
	var uid:=str(data.get("uid",""))
	var index:int=editor.doc.find_tile(uid)
	if index<0: return
	if kind=="join":
		if not rooms.has(uid):
			var tile:Array=editor.doc.data.layout.tiles[index]
			rooms[uid]={"members":{},"edits":tile[5].get("modification",{}).duplicate(true),"base":tile[0],"rev":0}
		rooms[uid].members[id]=true
		broadcast("state",{"uid":uid,"room":rooms[uid]})
		present(uid)
		return
	if not rooms.has(uid) or not rooms[uid].members.has(id): return
	if kind=="leave":
		drop_member(uid,id)
		return
	if not data.get("patch") is Dictionary or data.patch.size()>Recipe.LIMIT: return
	var room:Dictionary=rooms[uid]
	var patch:Dictionary=data.patch.duplicate(true)
	var previous=data.get("previous",{})
	if not previous is Dictionary:return
	# Two editors can change, for example, rotation and scale on the same building.
	# Transmit the fields that actually changed and retain the other editor's fields.
	for k in patch:
		if not k is String:return
		if not (k.begins_with("p_") or k.begins_with("i_")) or not patch[k] is Dictionary:continue
		var old=previous.get(k)
		var current=room.edits.get(k,{})
		if old==null:old={}
		if not old is Dictionary or not current is Dictionary:continue
		if k.begins_with("i_") and not room.edits.has(k) and not old.is_empty():
			error_for(id,uid,"That piece was removed by another editor.")
			return
		patch[k]=Recipe.apply(current,Recipe.patches(old,patch[k]))
	var next:=Recipe.apply(room.edits,patch)
	if not Recipe.valid(next,room.base):
		error_for(id,uid,"Tile edit exceeds the supported range or piece limit.")
		return
	if party.active():
		var track:Dictionary=editor.doc.data.duplicate(true)
		for other_uid in rooms:
			var spot:int=editor.doc.find_tile(other_uid)
			if spot>=0:track.layout.tiles[spot][5].modification=rooms[other_uid].edits
		track.layout.tiles[index][5].modification=next
		if party.pack(track).is_empty():
			error_for(id,uid,"This edit exceeds the party track transfer limit.")
			return
	room.edits=next
	room.rev+=1
	broadcast("patch",{"uid":uid,"patch":patch,"rev":room.rev})
	present(uid)

func present(uid: String) -> void:
	var room:Dictionary=rooms[uid]
	if not room.members.has(my_id()): return
	if pending==uid:
		pending=""
		editor.show_tile_workspace(uid,room)
	elif is_instance_valid(editor.tile_workspace) and editor.tile_workspace.uid==uid:
		editor.tile_workspace.receive(room.edits)

func drop_member(uid: String,id: String) -> void:
	var room:Dictionary=rooms[uid]
	room.members.erase(id)
	if not room.members.is_empty():
		broadcast("state",{"uid":uid,"room":room})
		return
	var index:int=editor.doc.find_tile(uid)
	if index>=0:
		var props:Dictionary=editor.doc.properties(editor.doc.key("Tile",index),true)
		if props.get("modification",{})!=room.edits:
			editor.doc.begin_edit()
			if room.edits.is_empty(): props.erase("modification")
			else: props.modification=room.edits.duplicate(true)
			save_committed_track()
	rooms.erase(uid)
	broadcast("end",{"uid":uid})

func forget(id: String) -> void:
	if party.host!=Online.local_id: return
	for uid in rooms.keys():
		if rooms[uid].members.has(id): drop_member(uid,id)

func compatible(doc: Dictionary) -> bool:
	for uid in rooms:
		var old:int=editor.doc.find_tile(uid)
		var committed:Dictionary=editor.doc.properties(editor.doc.key("Tile",old)).get("modification",{}) if old>=0 else {}
		var found:=false
		for tile in doc.layout.tiles:
			if tile.size()>5 and tile[5].get("tile_uid","")==uid and tile[0]==rooms[uid].base and tile[5].get("modification",{})==committed:
				found=true
				break
		if not found: return false
	return true

func go_offline() -> void:
	var current:String=editor.tile_workspace.uid if is_instance_valid(editor.tile_workspace) else ""
	pending_leaves.clear()
	var changed:=false
	for uid in rooms.keys():
		if uid==current:
			rooms[uid].members={"local":true}
			continue
		var index:int=editor.doc.find_tile(uid)
		if index>=0:
			var opts:Dictionary=editor.doc.properties(editor.doc.key("Tile",index),true)
			var edits:Dictionary=rooms[uid].edits
			if opts.get("modification",{})!=edits:
				if not changed:editor.doc.begin_edit()
				changed=true
				if edits.is_empty():opts.erase("modification")
				else:opts.modification=edits.duplicate(true)
		rooms.erase(uid)
	if changed:save_committed_track()

func save_committed_track() -> void:
	# Original race assets are read-only. The first commit creates a user track;
	# later commits save that same file on the authority's machine.
	if editor.doc.filename!="" and editor.doc.filename.get_base_dir()!=editor.doc.DIRECTORY:
		editor.doc.filename=""
	var issue:String=editor.doc.save_track()
	editor.updated()
	if not issue.is_empty():editor.message("Applied tile edits in memory. Saving the track failed: "+issue)
	else:editor.message("Applied tile edits and saved "+editor.doc.filename.get_file())
