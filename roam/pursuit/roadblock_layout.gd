extends RefCounted

const SIGN := "StopSign_Object"
const BARREL := "OilDrumExplosive_Object"
const TURRET := "MiniGunTurret"

static func roll(stars: int, rng: RandomNumberGenerator) -> Array:
	var side:=1 if rng.randi_range(0,1)==1 else -1
	var double:=rng.randi_range(0,1)==1
	var slots: Array=[]
	for i in 2:
		var x: float=side*(1 if i==0 else -1)*3.35
		var kind:=("swat_blocker" if stars>=4 else "blocker") if i==0 else ("blocker" if double else SIGN)
		var yaw:=rng.randf_range(-0.22,0.22)
		if kind!=SIGN: yaw+=(PI/2 if rng.randi_range(0,1)==1 else -PI/2)
		slots.append([kind,Vector3(x,0,0),yaw])
	if rng.randi_range(0,2)==0:
		slots.append([BARREL,Vector3(8.2 if rng.randi_range(0,1)==1 else -8.2,0,0.7),rng.randf_range(-PI,PI)])
	if stars>=4:
		var flank:=1 if rng.randi_range(0,1)==1 else -1
		for i in rng.randi_range(1,2):
			slots.append([TURRET,Vector3(flank*(1 if i==0 else -1)*3.6,0,rng.randf_range(3.2,4.0)),PI])
	return slots

static func place(slots: Array, road: Transform3D, space: PhysicsDirectSpaceState3D) -> Array:
	var placements: Array=[]
	var forward:=-road.basis.z
	for slot in slots:
		var at: Vector3=road*slot[1]
		var ground:=space.intersect_ray(PhysicsRayQueryParameters3D.create(at+Vector3.UP*3.5,at-Vector3.UP*5,1<<17))
		if ground.is_empty() or ground.normal.y<0.72 or absf(ground.position.y-road.origin.y)>3.2: return []
		var normal: Vector3=ground.normal
		var axes:=Basis.looking_at(forward.slide(normal).normalized(),normal).rotated(normal,slot[2])
		var car: bool=slot[0] in ["blocker","swat_blocker"]
		if car:
			var waist: Vector3=ground.position+normal
			var length:=3.6 if slot[0]=="swat_blocker" else 2.6
			for axis: Vector3 in [axes.z*length,axes.x*1.25]:
				if not space.intersect_ray(PhysicsRayQueryParameters3D.create(waist-axis,waist+axis,7)).is_empty(): return []
		placements.append([slot[0],Transform3D(axes,ground.position+normal*(0.35 if car else 0.04))])
	return placements
