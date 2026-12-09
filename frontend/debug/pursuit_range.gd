extends Node3D
## Practice vehicles are separate from wanted stars, race opponents and defense waves.
const Unit := preload("res://roam/pursuit/unit.gd")
const Visibility := preload("res://roam/pursuit/spawn_visibility.gd")
const Catalog := preload("res://vehicles/vehicle_catalog.gd")
const LIMIT:=12
var game
var roads:=preload("res://roam/pursuit/roads.gd").new()
var units:={}
var serial:=0
var sync_in:=0.0
var last_host:=false
var online:=false
var hub:=false
var hits:={}
var cleared:=false

static func install(scene) -> void:
	var range_node=new()
	range_node.name="PracticePursuit"
	range_node.game=scene
	range_node.hub=scene.has_method("remember")
	scene.add_child(range_node)
	if range_node.hub: range_node.roads=scene.pursuit.roads
	range_node.online=scene.is_in_group("online_game")
	if range_node.online: Online.world_packet.connect(range_node.receive)
	scene.arena.weapon_observed.connect(range_node.shot)
	range_node.set_physics_process(false)

func local_driver():
	return game.car if hub else game.player
func target_for(id: String):
	if not online or id==Online.local_id: return local_driver()
	return game.observer.remote.get(id) if game.observer else null
func host() -> bool:
	return not online or Online.is_room_leader()

func request(model: String,weapon: String) -> void:
	if not Campaign.state.get("cheat_save",false): return
	if host(): create_request(Online.local_id if online else "local",model,weapon)
	else: Online.broadcast_world("practice_add",{"model":model,"weapon":weapon},true,Online.transport.world_authority_id)

func clear_request() -> void:
	if host(): clear_owned(Online.local_id if online else "local")
	else: Online.broadcast_world("practice_clear",{},true,Online.transport.world_authority_id)

func clear_owned(id: String) -> void:
	for key in units.keys():
		if units[key].suspect==id: remove(key,false)

func create_request(id: String,model: String,weapon: String) -> void:
	if units.size()>=LIMIT or not Campaign.models.has(model) or not game.arena.weapons.has(weapon): return
	var target=target_for(id)
	if not is_instance_valid(target): return
	var spec:=Catalog.resolve(model)
	var point:Vector3=target.global_position-target.global_basis.z.slide(Vector3.UP).normalized()*38+target.global_basis.x*5
	var hit:=get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(point+Vector3.UP*100,point+Vector3.DOWN*170,1<<17))
	point.y=hit.get("position",target.global_position).y+(30.0 if spec.family=="Planes" else 0.65)
	var forward:=point.direction_to(target.global_position).slide(Vector3.UP).normalized()
	serial+=1
	spawn(serial,id,model,weapon,Transform3D(Basis.looking_at(forward if forward.length_squared()>0.5 else Vector3.FORWARD),point),false)

func spawn(id:int,driver:String,model:String,weapon:String,pose:Transform3D,replica:bool):
	var spec:=Catalog.resolve(model)
	var preset:={"model":model,"weapon":weapon,"siren":false,"airborne":spec.family=="Planes","health":float(spec.health),"speed":maxf(22,float(spec.maxspeed)*0.8)}
	var role:="fighter" if spec.family=="Planes" and model!="Apache" else "practice"
	var u:=Unit.new()
	u.setup(self,id,role,driver,preset,pose,replica)
	u.body.set_meta("practice_unit",self)
	units[id]=u
	set_physics_process(true)
	return u

func intercept(body,amount:float,source) -> bool:
	if not host():
		if source==local_driver() and amount>0 and is_finite(amount):
			var id:int=body.get_meta("pursuit_id")
			hits[id]=float(hits.get(id,0))+amount
		return true
	var u=units.get(body.get_meta("pursuit_id"))
	if u and u.fall_time>=0:
		u.wreck_health-=amount
		if u.wreck_health<=0: remove(u.id,true)
		return true
	return false

func remove(id:int,exploded:bool) -> void:
	var u=units.get(id)
	if not u:return
	units.erase(id)
	cleared=online and host()
	if exploded:
		if u.aircraft: u.Crash.burst(game.arena,u.body.global_position,u.body.global_basis.x,-u.body.global_basis.z,game.arena if host() else null,u.body)
		else: game.arena.show_explosion(u.body.global_position,7)
	u.crash.end_smoke()
	u.body.hide()
	u.body.queue_free()
	if online and host(): Online.broadcast_world("practice_remove",{"id":id,"boom":exploded})

func _physics_process(dt:float) -> void:
	var authority:=host()
	if last_host!=authority:
		for u in units.values(): u.body.set_physics_process(authority and not u.aircraft)
		last_host=authority
	for id in units.keys():
		var u=units[id]
		if not authority:
			u.present_replica(dt)
			continue
		var driver=target_for(u.suspect)
		if not is_instance_valid(driver):
			remove(id,false)
			continue
		if u.body.health<=0:
			if not u.aircraft: remove(id,true)
			else:
				if u.fall_time<0: u.start_fall()
				if u.falling_step(dt): remove(id,true)
			continue
		if (not hub and (game.stage!="racing" or game.paused)) or driver.health<=0 or driver.menu_protected:
			u.body.pursuit_input=Vector3.ZERO
			u.firing=false
			game.arena.set_gun_sound(u.body,"",false)
			continue
		if u.role=="fighter": u.fighter_pass(driver,dt)
		else: u.advance(dt,driver,{"last":driver.global_position,"hidden":0})
	if online:
		sync_in-=dt
		if sync_in<=0:
			sync_in=0.15
			if authority:
				var rows:=[]
				for u in units.values():
					rows.append([u.id,u.suspect,u.data.model,u.data.weapon,u.body.global_transform,u.body.velocity,u.aim,u.firing,u.body.health,u.fall_time>=0])
				Online.broadcast_world("practice_state",{"rows":rows},cleared)
				cleared=false
			elif not hits.is_empty():
				Online.broadcast_world("practice_hits",{"hits":hits.duplicate()},true,Online.transport.world_authority_id)
				hits.clear()
	if units.is_empty() and (not online or not cleared): set_physics_process(false)

func shot(car,weapon:String,port:int,p:Vector3,d:Vector3,length:float) -> void:
	if online and host() and car.has_meta("practice_unit"):
		Online.broadcast_world("practice_shot",{"id":car.get_meta("pursuit_id"),"w":weapon,"i":port,"p":p,"d":d,"length":length},false)

func receive(sender:String,kind:String,data:Dictionary) -> void:
	if not kind.begins_with("practice_"):return
	if host():
		if not is_instance_valid(target_for(sender)):return
		match kind:
			"practice_add": create_request(sender,str(data.get("model","")),str(data.get("weapon","")))
			"practice_clear": clear_owned(sender)
			"practice_hits":
				if not data.get("hits") is Dictionary:return
				for key in data.hits.keys().slice(0,LIMIT):
					var u=units.get(int(key))
					var n:=float(data.hits[key])
					if u and is_finite(n) and n>0:game.arena.damage(u.body,minf(n,10000),target_for(sender))
		return
	if sender!=Online.transport.world_authority_id:return
	if kind=="practice_remove":remove(int(data.get("id",-1)),bool(data.get("boom",false)))
	elif kind=="practice_state" and data.get("rows") is Array:
		var seen:={}
		for r in data.rows.slice(0,LIMIT):
			if not r is Array or r.size()!=10 or not Campaign.models.has(r[2]) or not game.arena.weapons.has(r[3]) or not r[4] is Transform3D or not r[4].is_finite() or not r[5] is Vector3 or not r[5].is_finite() or not r[6] is Vector3 or not r[6].is_finite(): continue
			var id:=int(r[0])
			serial=maxi(serial,id)
			seen[id]=true
			var u=units.get(id)
			if not u:u=spawn(id,r[1],r[2],r[3],r[4],true)
			u.proxy_pose=r[4]
			u.proxy_velocity=r[5]
			u.proxy_age=0
			u.aim=r[6]
			u.firing=r[7]
			u.body.health=r[8]
			if r[9] and u.fall_time<0:u.start_fall()
		for key in units.keys():
			if not seen.has(key):remove(key,false)
	elif kind=="practice_shot":
		var u=units.get(int(data.get("id",-1)))
		if not u or not u.mount or data.get("w")!=u.data.weapon or not data.get("p") is Vector3 or not data.p.is_finite() or not data.get("d") is Vector3 or not data.d.is_normalized():return
		var slot:Dictionary=game.arena.rigs[u.body][u.weapon_slot]
		if slot.data.has("br5"):
			preload("res://race/br5hd/arsenal.gd").fire(game.arena,u.body,slot,posmod(int(data.get("i",0)),u.mount.ports.size()),data.p,data.d,null,0,true,clampf(float(data.get("length",0)),0,1000))
		elif u.data.weapon=="Laser":
			u.laser_length=clampf(float(data.get("length",0)),0,500)
			u.laser_remaining=0.15
		elif u.weapon_slot==1 and not slot.data.has("designation"):u.show_projectile(data.p,data.d)
