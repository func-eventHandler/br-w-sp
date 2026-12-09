extends Node3D
## The room authority runs waves, damage, salvage and purchases. Other drivers
## send inputs and render replicas. Periodic checkpoints also support a host change.
const Ops := preload("res://race/defense/operations.gd")
const Unit := preload("res://roam/pursuit/unit.gd")
const Visibility := preload("res://roam/pursuit/spawn_visibility.gd")
const Core := preload("res://race/defense/base.gd")
const UI := preload("res://race/defense/command_post.gd")
const MAX_ACTIVE := 16
const MELTDOWN_SECONDS := 1.65
var roads:=preload("res://roam/pursuit/roads.gd").new()
var base:=Core.new()
var ui:=UI.new()
var game
var state:={"phase":"arrival","wave":0,"title":"First contact","timer":0.0,"hp":1200.0,"max_hp":1200.0,"bank":0,"armor":0,"gun":0,"ammo":0,"mag":0,"sites":{},"research":{},"drivers":{},"drops":{},"serial":0,"kills":0,"queue":[],"lanes":1,"interval":3.0,"spawn_wait":0.0,"spawned":0,"boss_phase":0,"resupply":0}
var units:={}
var drops:={}
var sync_wait:=0.0
var checkpoint_wait:=0.0
var dirty:=true
var guns:={}
var ram_wait:={}
var was_host:=false
var applied:=-1
var resupply:=-1
const BREAK_SONG:="OXM_LoadingMusic"
const BATTLE_SONG:="OXM_LoadingMusic"
var break_music:=false
var shown_bursts:=0
var last_wave:=0
var kill_pending:={}
var pending_hits:={}
var hit_wait:=0.0

func local_id() -> String:
	return Online.local_id if game.grid else "local"

func host() -> bool:
	return not game.grid or game.grid.is_host()

func bind(race) -> void:
	game=race
	game.player.set_meta("core_defense_driver",true)
	add_child(base)
	base.set_meta("defense_director",self)
	base.build(game)
	game.hud.add_child(ui)
	ui.bind(self)
	game.arena.weapon_observed.connect(observe_shot)
	if game.grid: Online.world_packet.connect(receive)
	ensure_drivers()

func humans() -> Dictionary:
	var result:={local_id():game.player}
	if game.observer and game.grid:
		for id in game.observer.remote:
			if id in game.grid.members and is_instance_valid(game.observer.remote[id]) and float(game.observer.frames.get(id,{}).get("age",100))<3:
				result[id]=game.observer.remote[id]
	return result

func ensure_drivers() -> void:
	for id in (game.grid.members if game.grid else ["local"]):
		if not state.drivers.has(id): state.drivers[id]=Ops.fresh_driver()

func remaining() -> int:
	return units.size()+state.queue.size()

func advance(dt: float) -> void:
	game.player.set_meta("defense_scoped",game.stage=="racing" and not game.paused and not ui.shopping and not DebugTools.dock and not Online.typing and not game.player.aiming_special() and game.player.health>0 and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT))
	var authority:=host()
	if authority!=was_host:
		for unit in units.values(): unit.body.set_physics_process(authority and not unit.aircraft)
		was_host=authority
	if authority:
		ensure_drivers()
		match state.phase:
			"arrival": next_wave()
			"wave": assault(dt)
			"break": intermission(dt)
			"meltdown": state.timer=maxf(0,float(state.timer)-dt)
		if state.phase!="meltdown": collect_cash()
	else:
		if state.phase=="meltdown": state.timer=maxf(0,float(state.timer)-dt)
		for unit in units.values(): unit.present_replica(dt)
		hit_wait-=dt
		if hit_wait<=0 and not pending_hits.is_empty():
			Online.broadcast_world("defense_hits",{"hits":pending_hits.duplicate()},true,Online.transport.world_authority_id)
			pending_hits.clear()
			hit_wait=0.1
	if game.grid and authority:
		checkpoint_wait-=dt
		sync_wait-=dt
		if dirty or checkpoint_wait<=0:
			Online.broadcast_world("defense_state",{"s":state},dirty)
			checkpoint_wait=0.65
			dirty=false
		if sync_wait<=0:
			publish_units()
			sync_wait=0.12
	game.player.set_meta("defense_intermission",state.phase=="break")
	visuals(dt)
	if state.phase=="meltdown" and state.timer<=0: game.conclude(false)

func skip_waves(count:int) -> void:
	if not host() or state.phase=="meltdown" or game.stage!="racing": return
	for id in units.keys(): erase_unit(id,false)
	state.sites.clear()
	guns.clear()
	state.wave+=clampi(count,1,100)-1
	next_wave()
	if game.grid: publish_units()

func next_wave() -> void:
	state.wave+=1
	var plan:=Ops.plan(state.wave,maxi(1,humans().size()))
	state.phase="wave"
	state.title=plan.name
	state.queue=plan.roster
	state.lanes=plan.lanes
	state.interval=plan.interval
	state.spawn_wait=0.3
	state.spawned=0
	state.boss_phase=0
	dirty=true

func assault(dt: float) -> void:
	state.spawn_wait-=dt
	if state.spawn_wait<=0 and not state.queue.is_empty() and units.size()<MAX_ACTIVE:
		var row: Array=state.queue.pop_front()
		var i:=int(state.spawned)
		var heading: Vector3=Ops.CARDINALS[posmod(int(state.wave)-1+i%int(state.lanes),4)]
		var pos:=heading*(151+8*(i%3))+heading.cross(Vector3.UP)*(i%5-2)*3.2
		pos.y=31.0 if Ops.CAMPAIGN.data.units[row[0]].airborne else 0.6
		state.serial+=1
		spawn(state.serial,row[0],row[1],Transform3D(Basis.looking_at(-heading),pos),false)
		state.spawned+=1
		state.spawn_wait=state.interval
	var players:=humans()
	for id in units.keys():
		var u=units.get(id)
		if not u or kill_pending.has(id): continue
		var b=u.body
		if b.health<=0:
			kill(id)
			continue
		var target=base
		var closest:=58.0*58.0 if id%3==0 else 17.0*17.0
		for car in players.values():
			if car.health<=0 or not car.visible or car.menu_protected: continue
			var distance:float=b.global_position.distance_squared_to(car.global_position)
			if distance<closest:
				target=car
				closest=distance
		if u.data.kind=="fighter":
			u.fighter_pass(target,dt)
		else: u.advance(dt,target,{"last":target.global_position,"hidden":0})
		if not u.aircraft and b.global_position.slide(Vector3.UP).length()<7.3:
			ram_wait[id]=float(ram_wait.get(id,0.0))-dt
			if ram_wait[id]<=0:
				core_hit(9.0+float(state.wave)*0.45+(30 if u.data.elite else 0))
				ram_wait[id]=1.7
		if u.data.kind=="overlord": boss_step(u)
		if state.phase=="meltdown": return
	towers(dt)
	if state.queue.is_empty() and units.is_empty():
		state.phase="break"
		state.timer=60.0
		state.sites.clear()
		guns.clear()
		dirty=true

func boss_step(u) -> void:
	var fraction:float=u.body.health/u.body.max_health
	var phase:=2 if fraction<=0.33 else (1 if fraction<=0.68 else 0)
	if phase<=int(state.boss_phase): return
	state.boss_phase=phase
	for i in 4: state.queue.push_front(["gunship" if i%2 else ("rhino" if phase==1 else "panzer"),false])
	state.spawn_wait=0
	game.arena.show_explosion(u.body.global_position+Vector3.UP*4,11)
	var path:=PackedVector3Array()
	var p:Vector3=game.player.global_position
	var side:=Vector3.RIGHT.rotated(Vector3.UP,phase*1.1)
	path.append(p-side*19)
	path.append(p+side*19)
	game.arena.orbital.fire_path(u.body,game.arena.weapons.OrbitalStrikeCannon,path)
	dirty=true

func spawn(id: int,kind: String,elite: bool,pose: Transform3D,replica: bool):
	var spec: Dictionary=Ops.CAMPAIGN.data.units[kind].duplicate()
	spec.merge({"siren":false,"kind":kind,"elite":elite},true)
	spec.health*= (1.0+0.016*maxi(0,state.wave-1))*(2.5 if elite else 1.0)*(1.0+0.28*(state.drivers.size()-1))
	var role: String=kind if kind in ["rhino","tank","gunship"] else ("gunship" if spec.weapon=="Gunship" else kind)
	var u:=Unit.new()
	u.setup(self,id,role,"",spec,pose,replica)
	u.body.set_meta("defense_director",self)
	u.data.weave=smoothstep(42,95,float(state.wave))
	units[id]=u
	if elite:
		var tag:=base.sign3d(u.body,("THE OVERLORD" if kind=="overlord" else "ELITE "+kind.to_upper()),Vector3.UP*5,Color("#ffc674"))
		tag.no_depth_test=true
		tag.name="BossTag"
	u.body.destroyed.connect(func(): if host(): kill_pending[id]=true)
	return u

func intercept(node,amount: float,attacker) -> bool:
	if not is_finite(amount) or amount<=0: return true
	var enemy:bool=is_instance_valid(attacker) and attacker.has_meta("pursuit_id")
	if node==base:
		if host() and enemy: core_hit(amount)
		return true
	if enemy or state.phase!="wave": return true
	if not host():
		if attacker==game.player:
			var id:int=node.get_meta("pursuit_id")
			pending_hits[id]=float(pending_hits.get(id,0))+amount
		return true
	return false

func core_hit(amount: float) -> void:
	if state.phase!="wave": return
	state.hp=maxf(0.0,float(state.hp)-amount)
	base.health=state.hp
	if state.hp<=0:
		state.phase="meltdown"
		state.timer=MELTDOWN_SECONDS
		dirty=true

func kill(id: int) -> void:
	if not units.has(id): return
	var u=units[id]
	var at: Vector3=u.body.global_position
	state.serial+=1
	state.drops[state.serial]=[Vector3(at.x,1.35,at.z),int(u.data.bounty)*(3 if u.data.elite else 1)]
	state.kills+=1
	# Bound long-session state while preserving all unclaimed salvage.
	if state.drops.size()>60:
		var oldest=state.drops.keys()[0]
		state.drops[state.serial][1]+=int(state.drops[oldest][1])
		state.drops.erase(oldest)
	erase_unit(id,true)
	if game.grid: Online.broadcast_world("defense_down",{"id":id})
	dirty=true

func erase_unit(id: int,fx: bool) -> void:
	var unit=units.get(id)
	if not unit: return
	units.erase(id)
	kill_pending.erase(id)
	ram_wait.erase(id)
	if fx:
		game.arena.show_explosion(unit.body.global_position,12 if unit.data.elite else 6)
		preload("res://worlds/wreckage.gd").spawn(game.arena,unit.body.global_position,"car",unit.body)
	unit.body.hide()
	unit.body.queue_free()

func collect_cash() -> void:
	var people:=humans()
	for key in state.drops.keys():
		var pickup: Array=state.drops[key]
		for car in people.values():
			if car.health>0 and car.visible and car.global_position.distance_squared_to(pickup[0])<24:
				state.bank+=int(pickup[1])
				state.drops.erase(key)
				game.arena.play_at("CashPickUp_SFX",pickup[0],-8)
				dirty=true
				break

func intermission(dt: float) -> void:
	state.timer-=dt
	var all_inside:=true
	var people:=humans()
	for id in (game.grid.members if game.grid else ["local"]):
		if game.grid and not Online.roster.has(id): continue
		var car=people.get(id)
		if not car or car.health<=0 or car.global_position.distance_to(Ops.SKIP)>Ops.SKIP_RADIUS:
			all_inside=false
			break
	if state.timer<=0 or all_inside: next_wave()

func purchase(key: String, quoted_price := -1) -> void:
	if host(): buy(local_id(),key,quoted_price)
	else: Online.broadcast_world("defense_buy",{"key":key,"price":quoted_price},true,Online.transport.world_authority_id)

func buy(id: String,key: String,quoted_price := -1) -> void:
	var person=humans().get(id)
	if state.phase!="break" or not person or person.health<=0 or person.global_position.distance_to(Ops.SHOP)>Ops.SHOP_RADIUS+1.5: return
	var driver:Dictionary=state.drivers[id]
	var available:=Ops.options(driver,state)
	if not available.has(key) or state.bank<int(available[key][1]): return
	if quoted_price>=0 and quoted_price!=int(available[key][1]): return
	state.bank-=int(available[key][1])
	match available[key][0]:
		"Primary","Secondary":
			driver.weapons=Ops.researched(driver)
			driver.weapons[key]=true
			driver[str(available[key][0]).to_lower()]=key
			driver.revision+=1
		"Garage":
			if key.begins_with("Drive "):
				driver.car=key.trim_prefix("Drive ")
				if not driver.cars.has(driver.car): driver.cars[driver.car]=[0,0,0,0]
			else: driver.cars[driver.car][Ops.STAT_NAMES.find(key)]+=1
			driver.revision+=1
		"Base":
			if key.begins_with("Repair"): state.hp=minf(state.max_hp,state.hp+400)
			elif key.begins_with("Reinforce"):
				state.armor+=1
				state.max_hp+=300
				state.hp+=300
			elif key.begins_with("Core turret"):
				state.gun+=1
				state.ammo=Ops.magazine(state)
			elif key.begins_with("Expand"):
				state.mag+=1
				state.ammo+=90
			else: state.ammo=Ops.magazine(state)
		"Support":
			if not state.has("research"): state.research={}
			if key in Ops.FIELD_RESEARCH: state.research[key]=true
			elif key=="Resupply team": state.resupply+=1
			else:
				var station:=str(state.sites.size())
				var at:=Vector3.FORWARD.rotated(Vector3.UP,TAU*int(station)/8+0.4)*14
				var type:="sam" if "SAM" in key else "gun"
				state.sites[station]={"type":type,"at":at}
				state.research[type]=true
	dirty=true

func towers(dt: float) -> void:
	var sites: Dictionary=state.sites.duplicate()
	if state.gun>0 and state.ammo>0: sites.core={"type":"core","at":Vector3.UP*6}
	for id in sites:
		guns[id]=float(guns.get(id,0.0))-dt
		if guns[id]>0: continue
		var entry: Dictionary=sites[id]
		var at: Vector3=entry.at
		var distance:=pow(95.0 if entry.type=="sam" else (50.0+7*int(state.gun) if id=="core" else 60.0),2)
		var tech:Dictionary=state.get("research",{})
		if entry.type=="sam" and tech.has("SAM guidance"): distance*=1.6
		var target
		for u in units.values():
			if u.body.health<=0 or (id!="core" and u.aircraft!=(entry.type=="sam")): continue
			var d:float=u.body.global_position.distance_squared_to(at)
			if d<distance:
				distance=d
				target=u.body
		if not target: continue
		var air:bool=entry.type=="sam"
		guns[id]=1.8 if air else (maxf(0.18,0.8-0.1*int(state.gun)) if id=="core" else 0.42)
		if id!="core" and not air and tech.has("Sentry servos"): guns[id]*=0.7
		if id=="core": state.ammo-=1
		var hit: Vector3=target.global_position+Vector3.UP
		base.fire_visual(id,at,hit,air)
		if game.grid: Online.broadcast_world("defense_tower",{"id":id,"p":at,"q":hit,"air":air},false)
		var damage:=float(state.gun)*8 if id=="core" else (38.0 if air else 7.0)
		if id!="core" and tech.has("Heavy interceptors" if air else "Sentry overdrive"): damage*=1.65
		game.arena.damage(target,damage,base)

func visuals(dt: float) -> void:
	if host():
		for id in kill_pending.keys(): kill(id)
	update_music(state.phase=="break")
	base.update_readout(state,dt)
	if state.wave!=last_wave:
		last_wave=state.wave
		game.sound("CountDownGo_SFX")
	for key in state.drops:
		if drops.has(key): continue
		var sprite:=Sprite3D.new()
		sprite.texture=preload("res://race/art/Cash.png")
		sprite.billboard=BaseMaterial3D.BILLBOARD_ENABLED
		sprite.pixel_size=2.7/sprite.texture.get_width()
		add_child(sprite)
		sprite.position=state.drops[key][0]
		drops[key]=sprite
	for key in drops.keys():
		if not state.drops.has(key):
			drops[key].queue_free()
			drops.erase(key)
	var driver: Dictionary=state.drivers.get(local_id(),{})
	if not driver.is_empty() and int(driver.revision)!=applied:
		applied=driver.revision
		Ops.apply_car(game,driver)
	if int(state.resupply)!=resupply:
		if resupply>=0: game.arena.refill(game.player)
		resupply=state.resupply
	if state.phase=="meltdown":
		var fraction:=clampf(1.0-float(state.timer)/MELTDOWN_SECONDS,0,1)
		game.world.set_reactor_blackout(0.26*smoothstep(0.0,0.5,fraction))
		game.world.sunlight.light_energy=lerpf(1.0,0.76,minf(1,4*fraction))
		game.world.environment_root.environment.adjustment_enabled=true
		game.world.environment_root.environment.adjustment_brightness=lerpf(1.0,0.91,minf(1,3*fraction))
		while shown_bursts<mini(8,1+floori(fraction*8)):
			var n:=shown_bursts
			shown_bursts+=1
			var at:=Vector3(sin(n*2.4)*2.7,1.0+fmod(n*1.7,4.0),cos(n*2.4)*2.7)
			game.arena.show_explosion(at,46.0 if n==7 else 9.0+n)
			if n==7:
				base.rotor.hide()
				if base.core_gun: base.core_gun.hide()
				base.label.hide()
				for child in base.get_children():
					if child is MeshInstance3D: child.hide()
	ui.refresh()

func update_music(intermission: bool) -> void:
	if intermission==break_music: return
	break_music=intermission
	if intermission:
		GameAudio.event_music=BREAK_SONG
		GameAudio.play_song(BREAK_SONG)
	elif GameAudio.event_music==BREAK_SONG:
		GameAudio.event_music=BATTLE_SONG
		GameAudio.play_song(BATTLE_SONG)

func _exit_tree() -> void:
	if break_music and GameAudio.event_music==BREAK_SONG or GameAudio.event_music==BATTLE_SONG: GameAudio.event_music=""

func observe_shot(car,weapon: String,_port: int,origin: Vector3,direction: Vector3,_length: float) -> void:
	if game.grid and host() and car.has_meta("pursuit_id") and weapon in ["MainGun","GrenadeLauncher"]:
		Online.broadcast_world("defense_shot",{"id":car.get_meta("pursuit_id"),"p":origin,"d":direction},false)

func publish_units() -> void:
	var rows:=[]
	for id in units:
		var u=units[id]
		rows.append([id,u.data.kind,u.data.elite,u.body.global_transform,u.body.velocity,u.body.health,u.aim,u.firing])
	Online.broadcast_world("defense_units",{"rows":rows},false)

func receive(sender: String,kind: String,packet: Dictionary) -> void:
	if not kind.begins_with("defense_") or not game.grid or sender not in game.grid.members: return
	if host():
		if kind=="defense_buy": buy(sender,str(packet.get("key","")),int(packet.get("price",-1)))
		elif kind=="defense_hits" and packet.get("hits") is Dictionary:
			var driver=humans().get(sender)
			if not driver: return
			for key in packet.hits.keys().slice(0,MAX_ACTIVE):
				var u=units.get(int(key))
				var amount:=float(packet.hits[key])
				if u and is_finite(amount) and amount>0: game.arena.damage(u.body,minf(amount,10000),driver)
		return
	if sender!=Online.transport.world_authority_id: return
	match kind:
		"defense_state":
			if packet.get("s") is Dictionary and packet.s.has_all(state.keys()):
				var previous: Dictionary=state
				state=packet.s
				if previous.phase=="meltdown" and state.phase=="meltdown":
					state.timer=minf(previous.timer,state.timer)
		"defense_units":
			if not packet.get("rows") is Array: return
			var seen:={}
			for row in packet.rows.slice(0,MAX_ACTIVE):
				if not row is Array or row.size()!=8 or not Ops.CAMPAIGN.data.units.has(row[1]) or not row[3] is Transform3D or not row[3].is_finite() or not row[4] is Vector3 or not row[4].is_finite() or not row[6] is Vector3 or not row[6].is_finite(): continue
				var id:=int(row[0])
				seen[id]=true
				var u=units.get(id)
				if not u: u=spawn(id,row[1],row[2],row[3],true)
				u.proxy_pose=row[3]
				u.proxy_velocity=row[4]
				u.proxy_age=0
				u.body.health=row[5]
				u.aim=row[6]
				u.firing=row[7]
			for key in units.keys():
				if not seen.has(key): erase_unit(key,false)
		"defense_down": erase_unit(int(packet.get("id",-1)),true)
		"defense_tower":
			if packet.get("p") is Vector3 and packet.p.is_finite() and packet.get("q") is Vector3 and packet.q.is_finite(): base.fire_visual(str(packet.id),packet.p,packet.q,packet.air)
		"defense_shot":
			var u=units.get(int(packet.get("id",-1)))
			if u and packet.get("p") is Vector3 and packet.p.is_finite() and packet.get("d") is Vector3 and packet.d.is_normalized(): u.show_projectile(packet.p,packet.d)
