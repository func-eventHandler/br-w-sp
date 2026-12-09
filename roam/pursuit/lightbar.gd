extends Node3D

var lenses: Array[MeshInstance3D]=[]
var materials: Array[StandardMaterial3D]=[]
var phase := -1

func fit(roof: Vector3, width: float) -> void:
	position=roof
	var base:=StandardMaterial3D.new()
	base.albedo_color=Color("202127")
	add_box(Vector3(width,0.07,0.28),Vector3.ZERO,base)
	for i in 2:
		var mat:=StandardMaterial3D.new()
		mat.albedo_color=Color("dc202c") if i==0 else Color("2359ff")
		mat.emission=mat.albedo_color
		mat.emission_enabled=true
		materials.append(mat)
		lenses.append(add_box(Vector3(width*0.43,0.12,0.25),Vector3(width*(0.255 if i else -0.255),0.08,0),mat))
	blink()

func add_box(extent: Vector3, offset: Vector3, mat: Material) -> MeshInstance3D:
	var part:=MeshInstance3D.new()
	var box:=BoxMesh.new()
	box.size=extent
	part.mesh=box
	part.material_override=mat
	part.position=offset
	add_child(part)
	return part

func blink() -> void:
	var next:=int(Time.get_ticks_msec()/95)%8
	if next==phase: return
	phase=next
	for i in 2:
		materials[i].emission_energy_multiplier=3.0 if phase in [i*4,i*4+2] else 0.06
