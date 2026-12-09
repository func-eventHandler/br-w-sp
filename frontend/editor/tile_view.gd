extends "res://frontend/editor/track_map.gd"

const Geometry:=preload("res://worlds/tile_edit/geometry.gd")
const Recipe:=preload("res://worlds/tile_edit/recipe.gd")
var studio
var model:Node3D
var pieces:Dictionary={}
var selected_id:=""
var surface_point:=Vector3.ZERO
var hit_surface:=false
var stroke:Array=[]
var painting:=false
var original:=Transform3D.IDENTITY
var widget_axis:=-1
var mouse_start:=Vector2.ZERO
var built:Dictionary={}
var built_source:=""
var width_markers:Dictionary={}
var guide_warp:=Geometry.Warp.new()
var highlighted:Array=[]

func render(tile: String,recipe: Dictionary) -> void:
	var diff:=Recipe.patches(built,recipe)
	# Pose fields only move the existing piece and its picking shape.
	var pose_only:=built_source==tile
	var warp:=Geometry.Warp.new()
	warp.configure(tile,recipe)
	guide_warp=warp
	for id in diff:
		if not pieces.has(id) or not (id.begins_with("p_") or id.begins_with("i_")) or recipe.get(id,{}).get("hidden",false) or (id.begins_with("i_") and not recipe.has(id)): pose_only=false
		elif warp.active and Geometry.Parts.resolve(tile,recipe,id).get("ground",false):pose_only=false
	if pose_only:
		for id in diff:
			var part:=Geometry.Parts.resolve(tile,recipe,id)
			pieces[id].transform=Geometry.transform(part,recipe.get(id,{}),warp)
	else:
		if is_instance_valid(model): model.free()
		pieces.clear()
		model=Geometry.build(tile,recipe,true)
		library._prepare(model,false)
		library.add_child(model)
		for m:MeshInstance3D in model.get_children():
			var id:String=m.get_meta("tile_part")
			pieces[id]=m
			if not m.visible and studio.show_collision:
				m.show()
				var wire:=StandardMaterial3D.new()
				wire.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
				wire.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
				wire.albedo_color=Color(1,0.42,0.15,0.25)
				m.material_override=wire
			if not m.visible:continue
			var body:=StaticBody3D.new()
			m.add_child(body)
			body.set_meta("part",id)
			var col:=CollisionShape3D.new()
			col.shape=m.mesh.create_trimesh_shape()
			if col.shape: col.shape.backface_collision=true
			body.add_child(col)
	built_source=tile
	built=recipe.duplicate(true)
	choose(selected_id)

func choose(id: String) -> void:
	for k in highlighted:
		if pieces.has(k):pieces[k].material_overlay=null
	selected_id=id
	highlighted=studio.group.duplicate() if studio else []
	for k in highlighted:
		if pieces.has(k):pieces[k].material_overlay=highlight_material
	refresh_view()

func refresh_view() -> void:
	if not gizmo.is_inside_tree():return
	gizmo.visible=pieces.has(selected_id) and studio!=null and studio.mode in ["Move","Rotate","Scale"]
	if gizmo.visible:
		gizmo.position=pieces[selected_id].position
		gizmo.scale=Vector3.ONE*maxf(0.1,(gizmo.position-camera.position).dot(-camera.basis.z))*80/maxf(1,size.y)
	overlay.queue_redraw()

func frame_piece() -> void:
	var at:=Vector3.ZERO
	var distance:=225.0
	if pieces.has(selected_id):
		var m:MeshInstance3D=pieces[selected_id]
		at=m.position
		distance=clampf((m.transform*m.get_aabb()).size.length()*1.25,4,270)
	center=Vector2(at.x,at.z)
	orbit_height=at.y
	view_height=distance
	refresh_camera()

func ray(mouse: Vector2) -> Dictionary:
	var uv:=mouse*Vector2(viewport3d.size)/size.max(Vector2.ONE)
	var eye:=camera.project_ray_origin(uv)
	var dir:=camera.project_ray_normal(uv)
	return camera.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(eye,eye+dir*3500))

func draw_overlay() -> void:
	if not studio or not studio.is_node_ready(): return
	if studio.mode in ["Raise","Lower"] and hit_surface and mouse_here:
		var ring:=PackedVector2Array()
		for i in 41:
			var a:=TAU*i/40
			var pos:Vector3=surface_point+Vector3(cos(a),0,sin(a))*studio.radius.value
			if camera.is_position_behind(pos): return
			ring.append(to_screen(pos))
		overlay.draw_polyline(ring,Color.SKY_BLUE,1.5,true)
		for p:Vector3 in stroke:
			if not camera.is_position_behind(p): overlay.draw_circle(to_screen(p),2,Color.WHITE)
	if studio.mode=="Road width":
		var path:PackedVector3Array=studio.guide()
		var prev:=Vector3.ZERO
		for i in path.size():
			var p:=path[i]+guide_warp.offset(path[i])
			if i>0 and not camera.is_position_behind(p) and not camera.is_position_behind(prev): overlay.draw_line(to_screen(prev),to_screen(p),Color.AQUAMARINE,2,true)
			prev=p
		for id in width_markers:
			var p:Vector3=width_markers[id]
			if not camera.is_position_behind(p):overlay.draw_circle(to_screen(p),6,Color.GOLD if selected_id==id else Color.SKY_BLUE)

func _gui_input(event: InputEvent) -> void:
	if not studio: return
	if event is InputEventMouseButton:
		grab_focus()
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN,MOUSE_BUTTON_RIGHT]:
			super._gui_input(event)
			return
		if event.button_index!=MOUSE_BUTTON_LEFT:return
		if event.pressed:
			var h:=ray(event.position)
			var idx:=gizmo.hit(event.position,to_screen) if gizmo.visible else -1
			if idx>=0:
				widget_axis=idx;original=pieces[selected_id].transform;mouse_start=event.position
			elif studio.mode in ["Raise","Lower"]:
				painting=true
				stroke.clear()
				if not h.is_empty():stroke.append(h.position)
			elif studio.mode=="Road width":
				for id in width_markers:
					if to_screen(width_markers[id]).distance_to(event.position)<10:
						studio.select_id(id)
						accept_event();return
				if not h.is_empty():studio.width_point(h.position)
			elif studio.add_pending and not h.is_empty():studio.place_donor(h.position)
			else:
				var picked:=str(h.collider.get_meta("part","")) if not h.is_empty() else ""
				if event.shift_pressed:studio.toggle_piece(picked)
				else:studio.select_id(picked)
		else:
			if widget_axis>=0:
				var xf:Transform3D=pieces[selected_id].transform if pieces.has(selected_id) else original
				widget_axis=-1
				if xf!=original:studio.store_pose(xf)
			if painting:
				painting=false
				studio.sculpt(stroke)
				stroke.clear()
		accept_event()
	elif event is InputEventMouseMotion:
		if orbit:
			var eye:=camera.position
			orbit_yaw-=event.relative.x*0.008
			orbit_pitch=clampf(orbit_pitch+event.relative.y*0.008,-1.52,1.52)
			var look:=Vector3(sin(orbit_yaw)*cos(orbit_pitch),sin(orbit_pitch),cos(orbit_yaw)*cos(orbit_pitch))
			var aim:=eye-look*view_height
			center=Vector2(aim.x,aim.z);orbit_height=aim.y;refresh_camera()
		elif widget_axis>=0 and pieces.has(selected_id):
			var axis:Vector3=gizmo.AXES[widget_axis]
			var screen:=to_screen(original.origin+axis*gizmo.scale.x)-to_screen(original.origin)
			var amount:float=(event.position-mouse_start).dot(screen.normalized())/maxf(12,screen.length())
			var xf:=original
			match studio.mode:
				"Rotate": xf.basis=xf.basis.rotated(axis,amount)
				"Move": xf.origin+=axis*amount*gizmo.scale.x
				"Scale": xf.basis=xf.basis.scaled_local(Vector3.ONE+axis*(clampf(1+amount,0.03,20)-1))
			pieces[selected_id].transform=xf
		else:
			var h:=ray(event.position)
			hit_surface=not h.is_empty()
			if hit_surface:
				surface_point=h.position
				if painting and stroke.size()<32 and (stroke.is_empty() or surface_point.distance_to(stroke.back())>maxf(2,studio.radius.value*0.4)):stroke.append(surface_point)
		refresh_view()
