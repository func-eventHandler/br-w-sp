extends Node

signal connected
signal connection_failed(reason: String)
signal disconnected(reason: String)
signal roster_changed
signal message_added(channel: String)
signal chat_changed
signal editor_packet(sender: String, kind: String, data: Dictionary)
signal party_changed
signal world_packet(peer_id: String, kind: String, data: Dictionary)
signal world_peer_left(id: String)
signal launch_requested(id: String, document: Dictionary)

var enabled := false
var global_ready := false
var world_ready := false
var local_id := ""
var username := ""
var room_key := ""
var location := "Main menu"
var roster := {}
var channels := {}
var party := {}
var invitations := {}
var typing := false
var show_names := true
var active_channel := "global"
var transport
var social
var commands
var hud_mode := "on"
var fps_visible := true
var races
var chat_layer
var profile_color := "ffdc84"
var gradient := ""
var heartbeat := 0.0
var game_ref: WeakRef
var seen := {}
var last_disconnect := ""
var joined_before := false
var global_lost_at := 0
var outbox := {}
var delivered := {}
var resend_at := 0
var region := ""
var last_reason := ""
var ping_requests := {}
var verbose_net := false
var reconnects := 0
var load_times := {}
var load_stage := ""
var longest_frame_ms := 0
var last_frame_at := 0
var stage_sample_at := 0
var trace_log = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

func start(handle: String, selected_region := "") -> void:
	if enabled: return
	region = selected_region
	last_reason = ""
	load_times.clear()
	load_stage=""
	longest_frame_ms=0
	last_frame_at=0
	reconnects = 0
	username = handle.strip_edges().left(24)
	enabled = true
	trace_log.start(username)
	commands = null
	social = load("res://multiplayer/social.gd").new(self) # not implemented
	races = load("res://multiplayer/party_races.gd").new(self)
	transport = load("res://multiplayer/transport.gd").new()
	add_child(transport)
	transport.global_received.connect(_receive)
	transport.world_received.connect(_world_receive)
	transport.global_peer_left.connect(_peer_disconnecting)
	transport.world_peer_left.connect(func(id: String): world_peer_left.emit(id))
	transport.global_peer_joined.connect(func(id: String):
		announce(true,id)
		social.authorize_operator(id))
	transport.authority_changed.connect(social.lobby_leader_changed)
	transport.scope_connected.connect(_joined)
	transport.scope_disconnected.connect(_lost)
	transport.trace_log = trace_log
	transport.start(username,network_region())
	if is_instance_valid(transport): local_id = transport.local_id

func stop() -> void:
	if enabled:
		trace_log.sample(self)
		trace_log.event("session_stopped")
	if commands:
		commands.stop_watch()
		world_packet.disconnect(commands._packet)
	commands = null
	hud_mode = "on"
	fps_visible = true
	enabled = false
	global_ready = false
	world_ready = false
	typing = false
	if is_instance_valid(transport):
		transport.shutdown()
		transport.queue_free()
	transport = null
	if is_instance_valid(chat_layer): chat_layer.queue_free()
	chat_layer = null
	social = null
	races = null
	roster.clear()
	seen.clear()
	outbox.clear()
	delivered.clear()
	ping_requests.clear()
	joined_before = false
	global_lost_at = 0
	party.clear()
	invitations.clear()
	channels.clear()
	room_key = ""
	location = "Main menu"
	active_channel = "global"
	local_id = ""
	show_names = true
	gradient = ""
	profile_color = "ffdc84"
	game_ref = null

func _joined(scope: String) -> void:
	if not enabled: return
	local_id = str(transport.local_id)
	if scope == "global":
		if joined_before:
			reconnects += 1
			note("Reconnected. Restoring %s." % location)
		joined_before = true
		global_lost_at = 0
		for id: String in seen: seen[id] = Time.get_ticks_msec()
		global_ready = true
		announce(true)
		if not is_instance_valid(chat_layer):
			chat_layer = load("res://multiplayer/chat.gd").new()
			add_child(chat_layer)
			note("Press / to chat. Type /help for commands.")
		# The menu loads a 3D scene when this signal fires. Leave the native
		# room-joined callback before changing the scene tree.
		_notify_connected.call_deferred(transport.get_instance_id())
	else:
		world_ready = true

func _lost(scope: String, reason: String) -> void:
	if not enabled: return
	if scope != "global":
		world_ready = false
		if not reason.is_empty(): note("Room connection: " + reason)
		return
	if joined_before or (is_instance_valid(transport) and transport.channel):
		global_ready = false
		if global_lost_at == 0:
			global_lost_at = Time.get_ticks_msec()
			last_reason = reason
			if joined_before: note(" disconnected (%s). Retrying in %s." % [reason, network_region()])
		return
	close_connection(reason)

func _notify_connected(transport_id: int) -> void:
	if enabled and global_ready and is_instance_valid(transport) and transport.get_instance_id() == transport_id:
		connected.emit()

func close_connection(reason: String) -> void:
	var had_connection := joined_before
	stop()
	if had_connection:
		last_disconnect = reason if reason else "The multiplayer connection closed."
		disconnected.emit(last_disconnect)
	else: connection_failed.emit(reason)

func _process(delta: float) -> void:
	if not enabled: return
	var frame_at:=Time.get_ticks_msec()
	if last_frame_at>0:
		var gap:=frame_at-last_frame_at
		longest_frame_ms=maxi(longest_frame_ms,gap)
		_sample_load_stage(frame_at)
	trace_log.update(self,frame_at,frame_at-last_frame_at if last_frame_at>0 else 0)
	last_frame_at=frame_at
	for id in ping_requests.keys():
		if Time.get_ticks_msec()-int(ping_requests[id])>10000:
			ping_requests.erase(id)
			note("Ping to %s timed out." % label(id))
	if not global_ready:
		if enabled and global_lost_at > 0 and Time.get_ticks_msec()-global_lost_at > 45000:
			close_connection("Could not reconnec.")
		return
	if Time.get_ticks_msec() >= resend_at:
		resend_at = Time.get_ticks_msec()+500
		_retry_direct()
	heartbeat += delta
	if heartbeat >= 4.0:
		heartbeat = 0.0
		announce()
		social.retry_accept()
		for id: String in seen.keys():
			if id != local_id and Time.get_ticks_msec() - int(seen[id]) > 35000: _peer_left(id)
	if commands: commands.tick(delta)
	if races != null: races.tick()

func prepare_game(game: Node) -> void:
	if not enabled: return
	game_ref = weakref(game)
	game.add_to_group("online_game")
	if game.has_method("remember"):
		races.reset()
		var region := str(Campaign.state.world)
		enter_location("world-" + region, region)
	elif not races.current.is_empty():
		enter_location("race-" + str(races.current.key), races.current.title)

func enter_location(key: String, label: String) -> void:
	if not enabled: return
	location = label
	var old := room_key
	room_key = key
	if key != old:
		world_ready = false
		if active_channel == "room:" + old: active_channel = "room:" + key if key else "global"
		var members: Array = races.current.get("members",[]) if key.begins_with("race-") else []
		transport.join_world(key,members)
	announce()
	chat_changed.emit()

func announce(greet := false, target := "") -> void:
	if not global_ready: return
	var data := {"name":username,"world":location,"room":room_key,"color":profile_color,"gradient":gradient}
	roster[local_id] = data
	transport.send_global("hello" if greet else "presence",data,target)
	roster_changed.emit()

func send(kind: String, data: Dictionary, target: String = "") -> void:
	if not enabled: return
	if target == local_id:
		_receive(local_id,kind,data)
		return
	if target.is_empty() or kind in ["race_grid_ready","race_grid_start"]:
		if global_ready: transport.send_global(kind,data,target)
		return
	var token := Crypto.new().generate_random_bytes(12).hex_encode()
	var envelope := {"token":token,"kind":kind,"data":data.duplicate(true)}
	outbox[token] = {"packet":envelope,"recipient":target,"created":Time.get_ticks_msec(),"due":Time.get_ticks_msec()+4500}
	if global_ready: transport.send_global("direct",envelope,target)

func _retry_direct() -> void:
	var now := Time.get_ticks_msec()
	for token: String in outbox.keys():
		var row: Dictionary = outbox[token]
		if now - int(row.created) >= 90000:
			outbox.erase(token)
			if row.packet.kind in ["whisper","party_chat","invite","race_launch","race_request"]:
				note("Delivery to %s timed out." % label(row.recipient))
		elif now >= int(row.due):
			row.due = now + 4500
			transport.send_global("direct",row.packet,row.recipient)
	for key: String in delivered.keys():
		if now - int(delivered[key]) > 95000: delivered.erase(key)

func _direct(sender: String, packet: Dictionary) -> void:
	var token := str(packet.get("token",""))
	var kind := str(packet.get("kind",""))
	if token.length()!=24 or not token.is_valid_hex_number() or kind in ["direct","received","hello","presence"]: return
	if not packet.get("data") is Dictionary: return
	transport.send_global("received",{"token":token},sender)
	var key := sender+token
	if delivered.has(key): return
	delivered[key] = Time.get_ticks_msec()
	_receive(sender,kind,packet.data)

func has_world_audience() -> bool:
	return world_ready and is_instance_valid(transport) and not transport.world_peers.is_empty()

func broadcast_world(kind: String, data: Dictionary, reliable := true, target := "") -> void:
	if has_world_audience(): transport.send_world(kind,data,reliable,target)

func _world_receive(sender: String, kind: String, data: Dictionary) -> void:
	if not enabled or room_key.is_empty() or sender == local_id: return
	if kind == "room_chat":
		if data.get("room") == room_key: incoming("room:" + room_key,sender,data)
	else:
		world_packet.emit(sender,kind,data)

func _receive(sender: String, kind: String, data: Dictionary) -> void:
	if not enabled or sender.is_empty(): return
	seen[sender] = Time.get_ticks_msec()
	match kind:
		"ping":
			transport.send_global("pong",{"t":data.get("t",-1)},sender)
		"pong":
			if ping_requests.has(sender) and ping_requests[sender]==data.get("t"):
				note("%s round trip: %d ms" % [label(sender),Time.get_ticks_msec()-int(ping_requests[sender])])
				ping_requests.erase(sender)
		"direct": _direct(sender,data)
		"received":
			var token := str(data.get("token",""))
			if outbox.get(token,{}).get("recipient") == sender: outbox.erase(token)
		"hello","presence":
			var name_value := str(data.get("name","")).strip_edges().left(24)
			if not valid_name(name_value): return
			var profile := {"name":name_value,"world":str(data.get("world","")).left(64),"room":str(data.get("room","")).left(120),
				"color":Color.from_string(str(data.get("color","")),Color.WHITE).to_html(false),"gradient":str(data.get("gradient","")).left(12)}
			if roster.get(sender) != profile:
				if verbose_net: note("%s · %s" % [name_value,profile.world])
				roster[sender] = profile
				roster_changed.emit()
			if kind == "hello" and sender != local_id:
				announce(false,sender)
				social.renew_membership(sender)
				commands.replay(sender)
		"chat": incoming("global",sender,data)
		"whisper":
			incoming("dm:" + sender,sender,data)
		"party_chat":
			if sender in party.get("members",[]) and data.get("party") == party.get("id",""): incoming("party",sender,data)
		_:
			if kind.begins_with("edit_") and sender in party.get("members",[]) and data.get("party")==party.get("id",""): editor_packet.emit(sender,kind,data)
			elif kind.begins_with("race_"): races.receive(sender,kind,data)
			else: social.receive(sender,kind,data)

func _peer_disconnecting(id: String) -> void:
	if verbose_net: note("%s lost connection. Holding their party slot for 30 seconds." % label(id))
	# Presence ends with the transport connection. The party manager holds
	# the slot separately so a returning driver can recover the same race.
	_peer_left(id)
	for token: String in outbox.keys():
		var row: Dictionary = outbox[token]
		if row.recipient == id and row.packet.kind == "moderated": outbox.erase(token)

func _peer_left(id: String) -> void:
	if id == local_id or not enabled: return
	world_peer_left.emit(id)
	roster.erase(id)
	seen.erase(id)
	social.departed(id)
	roster_changed.emit()

static func valid_name(value: String) -> bool:
	if value.length() < 1 or value.length() > 24 or value.begins_with("/"): return false
	for index in value.length():
		if value.unicode_at(index) < 32 or value.unicode_at(index) == 127: return false
	return not value.strip_edges().is_empty()

func label(id: String) -> String:
	var base := str(roster.get(id,{}).get("name","Driver"))
	for other: String in roster:
		if other != id and str(roster[other].name).nocasecmp_to(base) == 0:
			return "%s#%s" % [base,id.left(5)]
	return base

func target_named(handle: String) -> String:
	for id: String in roster:
		if label(id).nocasecmp_to(handle.strip_edges()) == 0: return id
	return ""

func post(channel: String, sender: String, body: String) -> void:
	var rows: Array = channels.get(channel,[])
	var profile: Dictionary = roster.get(sender,{})
	rows.append({"sender":sender,"name":label(sender) if sender else "","world":profile.get("world",""),
		"color":profile.get("color","ffffff"),"gradient":profile.get("gradient",""),"body":body.left(480)})
	if rows.size() > 100: rows.pop_front()
	channels[channel] = rows
	message_added.emit(channel)
	chat_changed.emit()

func note(body: String) -> void:
	post(active_channel,"",body)

func incoming(channel: String, sender: String, data: Dictionary) -> void:
	var body := str(data.get("text","")).strip_edges().left(480)
	if not body.is_empty(): post(channel,sender,body)

func submit(body: String) -> void:
	body = body.strip_edges().left(480)
	if body.is_empty(): return
	if body.begins_with("/") and diagnostics(body): return
	if not global_ready:
		note("Offline. Use /net or /reconnect.")
		return
	if body.begins_with("/"):
		social.command(body)
	else:
		say(active_channel,body)

func load_mark(stage: String) -> void:
	if not enabled or stage == load_stage: return
	_sample_load_stage(Time.get_ticks_msec())
	load_stage = stage

func _sample_load_stage(now: int) -> void:
	if load_stage and stage_sample_at > 0:
		var elapsed := now - stage_sample_at
		load_times[load_stage] = maxi(load_times.get(load_stage,0),elapsed)
		if elapsed >= 1000:
			print("World load frame · %s · %d ms" % [load_stage,elapsed])
	stage_sample_at = now

func network_region() -> String:
	return "unimplemented"

func diagnostics(body: String) -> bool:
	var command := body.get_slice(" ",0).to_lower()
	if command=="/netdump":
		var args := body.substr(command.length()).strip_edges()
		var as_text := args.get_slice(" ",0).to_lower()=="text"
		trace_log.export_dump(self,args.substr(4).strip_edges() if as_text else args,as_text)
		return true
	if command not in ["/ping","/net","/peers","/reconnect","/netlog","/loadtimes","/netreset","/testrace"]: return false
	var channel = transport.channel if is_instance_valid(transport) else null
	if not is_instance_valid(channel): return true
	match command:
		"/loadtimes":
			var stages:=load_times.keys()
			stages.sort_custom(func(a,b):return load_times[a]>load_times[b])
			for label_value in stages.slice(0,4): note("%s: %d ms" % [label_value,load_times[label_value]])
			if stages.is_empty(): note("No world-loading frames recorded.")
		"/netreset":
			load_times.clear()
			longest_frame_ms=0
			channel.dropped_snapshots=0
			note("Frame and skipped-snapshot counters reset.")
		"/testrace":
			var id:=body.substr(command.length()).strip_edges()
			var main:=get_tree().current_scene
			if not Campaign.state.get("cheat_save",false) or not room_key.begins_with("world-") or not is_instance_valid(main) or not main.has_method("start_race"):
				note("Test races require a cheat save in a roam world.")
			elif not Campaign.events.has(id) or not str(Campaign.events[id].get("Ticket","")).begins_with("Ticket"): note("Use /testrace StreetLife1 or another ticket event ID.")
			else: main.call_deferred("start_race",id)
		"/reconnect":
			note("Requesting a fresh connection in " + network_region())
			channel.reconnect()
		"/net":
			note("%s · %s · %s · %d world peers · %d buffered bytes · %d skipped snapshots · %d reconnects" % [network_region(),"connected" if global_ready else "reconnecting",location,transport.world_peers.size(),channel.buffered_bytes(),channel.dropped_snapshots,reconnects])
			note("Longest game-loop gap: %d ms. Use /netreset before a drive." % longest_frame_ms)
			if last_reason: note("Last disconnect: "+last_reason)
		"/peers":
			for id in roster: note("%s · %s" % [label(id),roster[id].world])
		"/netlog":
			verbose_net = not verbose_net
			note("Detailed connection notices " + ("on" if verbose_net else "off"))
		"/ping":
			var name_arg := body.substr(command.length()).strip_edges()
			var id := target_named(name_arg) if name_arg else str(transport.global_peers.front() if not transport.global_peers.is_empty() else "")
			if id=="" or id==local_id or not global_ready: note("Ping needs another connected driver. Use /peers or /ping DRIVER.")
			else:
				var now := Time.get_ticks_msec()
				ping_requests[id] = now
				transport.send_global("ping",{"t":now},id)
	return true

func say(channel: String, body: String) -> void:
	var packet := {"text":body}
	if channel == "global":
		send("chat",packet)
	elif channel.begins_with("room:") and channel == "room:" + room_key and world_ready:
		packet.room = room_key
		broadcast_world("room_chat",packet)
	elif channel == "party" and not party.is_empty():
		packet.party = party.id
		for id: String in party.members:
			if id != local_id: send("party_chat",packet,id)
	elif channel.begins_with("dm:"):
		var id := channel.trim_prefix("dm:")
		if not roster.has(id):
			note("This player is offline.")
			return
		send("whisper",packet,id)
	else:
		note("This channel is unavailable.")
		return
	post(channel,local_id,body)

func can_damage(attacker_id: String) -> bool:
	var g=game_ref.get_ref() if game_ref else null
	if is_instance_valid(g) and g.get("minigames") and not g.minigames.state.is_empty():
		var s: Dictionary=g.minigames.state
		return s.phase=="live" and attacker_id in s.players and attacker_id not in s.out and local_id not in s.out and (s.mode not in ["convoy","showdown","copsnrobbers"] or s.team[attacker_id]!=s.team[local_id])
	return attacker_id not in party.get("members",[]) or bool(party.get("friendly_fire",false))

func is_room_leader() -> bool:
	return world_ready and transport.is_world_authority()

func request_race(id: String, document := {}) -> bool:
	return races.request(id,document) if enabled and races != null else false
