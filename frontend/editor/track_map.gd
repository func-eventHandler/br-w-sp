extends Control

signal map_clicked(pos: Vector3, insert: bool)
signal moved(sel: Dictionary, pos: Vector3)
signal selected(sel: Dictionary)
signal group_selected(items: Array)
signal transformed(delta: Vector3, turn: Basis)
signal hovered(pos: Vector3)

const Doc := preload("res://frontend/editor/track_document.gd")
const World := preload("res://worlds/world.gd")
var doc
var selection := {}
var items := []
var fly_speed := 130.0
var fast_speed := 500.0
var frame_tween: Tween
var highlight: Node3D
var highlight_material := StandardMaterial3D.new()
var preview_sky: Node3D
var orbit_yaw := 0.65
var orbit_pitch := 0.85
var orbit_height := 0.0
var gizmo := preload("res://frontend/editor/transform_gizmo.gd").new()
var active_axis := -1
var pivot := Vector3.ZERO
var group_delta := Vector3.ZERO
var group_turn := Basis.IDENTITY
var rectangle := false
var additive := false
var orbit := false
var latest_mouse := Vector2.ZERO
var preview_rows := {}
var tool := "Select"
var category := "Tile"
var asset := ""
var placement_yaw := 0.0
var placement_y := 0.0
var snap_size := 1.0
var center := Vector2.ZERO
var view_height := 650.0
var show_route := true
var show_props := true
var show_grid := true
var viewport3d := SubViewport.new()
var library := World.new()
var camera := Camera3D.new()
var overlay := Control.new()
var instances := {}
var ghost: Node3D
var ghost_id := ""
var placement_edits:Dictionary={}
var ghost_edits:Dictionary={}
var hover_point := Vector3.ZERO
var preview_origin := Callable()
var mouse_here := false
var dragging := false
var pan := false
var press_at := Vector2.ZERO
var drag_origin := Vector3.ZERO

func _ready() -> void:
	highlight_material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	highlight_material.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	highlight_material.albedo_color=Color(0.67,0.87,1.0,0.19)
	clip_contents=true
	focus_mode=FOCUS_ALL
	mouse_default_cursor_shape=CURSOR_CROSS
	var container:=SubViewportContainer.new()
	container.stretch=true
	container.mouse_filter=MOUSE_FILTER_IGNORE
	add_child(container)
	container.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	viewport3d.own_world_3d=true
	library.physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF
	camera.physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF
	viewport3d.handle_input_locally=false
	container.add_child(viewport3d)
	library.draw_distance=0.0
	viewport3d.add_child(library)
	var env:=WorldEnvironment.new()
	env.environment=Environment.new()
	env.environment.background_mode=Environment.BG_COLOR
	env.environment.background_color=Color("#172126")
	env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color=Color.WHITE
	env.set_meta("neutral",env.environment)
	viewport3d.add_child(env)
	var sun:=DirectionalLight3D.new()
	sun.rotation_degrees=Vector3(-60,-25,0)
	viewport3d.add_child(sun)
	camera.projection=Camera3D.PROJECTION_PERSPECTIVE
	camera.far=30000
	viewport3d.add_child(camera)
	camera.current=true
	viewport3d.add_child(gizmo)
	gizmo.hide()
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	overlay.mouse_filter=MOUSE_FILTER_IGNORE
	overlay.draw.connect(draw_overlay)
	resized.connect(refresh_camera)
	mouse_entered.connect(func(): mouse_here=true; update_ghost())
	mouse_exited.connect(func(): mouse_here=false; highlight_at(Vector2.ZERO); update_ghost())
	refresh_camera()

func refresh_camera() -> void:
	var target:=Vector3(center.x,orbit_height,center.y)
	var offset:=Vector3(sin(orbit_yaw)*cos(orbit_pitch),sin(orbit_pitch),cos(orbit_yaw)*cos(orbit_pitch))
	camera.position=target+offset*view_height
	camera.look_at(target)
	camera.size=view_height
	refresh_view()

func refresh_view() -> void:
	if gizmo.is_inside_tree():
		gizmo.visible=tool=="Select" and not items.is_empty()
		if gizmo.visible:
			var origin:=selection_center() if active_axis<0 else pivot+group_delta
			gizmo.position=origin
			gizmo.scale=Vector3.ONE*maxf(0.1,(origin-camera.position).dot(-camera.basis.z))*1.4*63/maxf(size.y,1)
	overlay.queue_redraw()
	viewport3d.render_target_update_mode=SubViewport.UPDATE_WHEN_VISIBLE

func from_screen(pos: Vector2, snap_it := false) -> Vector3:
	var h:=maxf(1,size.y)
	var flat: Vector2=center+(pos-size*0.5)*view_height/h
	if camera.is_inside_tree():
		var uv:=pos*Vector2(viewport3d.size)/size.max(Vector2.ONE)
		var hit=Plane(Vector3.UP,placement_y).intersects_ray(camera.project_ray_origin(uv),camera.project_ray_normal(uv))
		if hit is Vector3: flat=Vector2(hit.x,hit.z)
	if snap_it and snap_size>0:
		flat=flat.snapped(Vector2.ONE*snap_size)
	return Vector3(flat.x,placement_y,flat.y)

func to_screen(pos: Vector3) -> Vector2:
	if camera.is_inside_tree():
		return camera.unproject_position(pos)*size/Vector2(viewport3d.size).max(Vector2.ONE)
	return (Vector2(pos.x,pos.z)-center)*maxf(1,size.y)/view_height+size*0.5

func frame_selection() -> void:
	if items.is_empty():
		frame_all()
		return
	var target:=selection_center()
	var radius:=3.0
	for item in items:
		var point: Vector3=doc.position_of(item)
		var key: String="t"+str(item.index) if item.kind=="Tile" else str(item.get("id",""))+str(item.index)
		var node=instances.get(key)
		if is_instance_valid(node):
			for mesh in node.find_children("*","MeshInstance3D",true,false):
				var box: AABB=mesh.global_transform*mesh.get_aabb()
				for i in 8: radius=maxf(radius,target.distance_to(box.get_endpoint(i)))
		else: radius=maxf(radius,target.distance_to(point)+2)
	if frame_tween: frame_tween.kill()
	frame_tween=create_tween().set_parallel(true).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	frame_tween.tween_method(func(v:Vector2):center=v;refresh_camera(),center,Vector2(target.x,target.z),0.35)
	frame_tween.tween_property(self,"orbit_height",target.y,0.35)
	frame_tween.tween_property(self,"view_height",clampf(radius*1.4/sin(deg_to_rad(camera.fov*0.5)),6,22000),0.35)
	frame_tween.finished.connect(refresh_camera)

func _process(delta: float) -> void:
	if not has_focus() or not is_visible_in_tree(): return
	var forward: Vector3=-camera.basis.z
	var movement:=forward*(int(Input.is_physical_key_pressed(KEY_W))-int(Input.is_physical_key_pressed(KEY_S)))
	movement+=camera.basis.x*(int(Input.is_physical_key_pressed(KEY_D))-int(Input.is_physical_key_pressed(KEY_A)))
	movement.y+=int(Input.is_physical_key_pressed(KEY_E))-int(Input.is_physical_key_pressed(KEY_Q))
	if movement.is_zero_approx() or Input.is_key_pressed(KEY_CTRL): return
	var step:=movement.normalized()*delta*(fast_speed if Input.is_key_pressed(KEY_SHIFT) else fly_speed)
	center+=Vector2(step.x,step.z)
	orbit_height+=step.y
	refresh_camera()

func frame_all() -> void:
	if frame_tween: frame_tween.kill()
	var bounds:=Rect2()
	var points: Array=doc.data.layout.tiles.map(func(t):return t[1])
	if points.is_empty(): points=doc.data.layout.route
	for i in points.size():
		var pos:=Vector2(points[i][0],points[i][2])
		bounds=Rect2(pos,Vector2.ZERO) if i==0 else bounds.expand(pos)
	center=bounds.get_center()
	var extent: Vector2=bounds.size+Vector2.ONE*270
	view_height=clampf(maxf(extent.y,extent.x*size.y/maxf(1,size.x))*1.08,35,22000)
	refresh_camera()

func sync() -> void:
	var current: Dictionary={}
	for i in doc.data.layout.tiles.size():
		var t: Array=doc.data.layout.tiles[i]
		sync_node(current,"t"+str(i),t[0],Doc.vector(t[1]),Doc.tile_basis(t),t[5].get("modification",{}) if t.size()>5 else {})
	if show_props:
		for id: String in doc.data.layout.markers:
			if not id.ends_with("_Object") or id.ends_with("Start_Object"): continue
			var rows: Array=doc.data.layout.markers[id]
			for i in rows.size():
				var r: Array=rows[i]
				var basis:=Basis(Quaternion(r[3],r[4],r[5],r[6]).normalized())
				if r.size()>7: basis=basis.scaled_local(Doc.vector(r[7].get("scale",[1,1,1])))
				sync_node(current,id+str(i),id,Doc.vector(r),basis)
	for k in instances.keys():
		if not current.has(k):
			instances[k].free()
			instances.erase(k)
	update_ghost()
	refresh_view()

func sync_node(current: Dictionary, key: String, id: String, at: Vector3, orientation: Basis, edits: Dictionary={}) -> void:
	current[key]=true
	var n=instances.get(key)
	if is_instance_valid(n) and (n.get_meta("asset")!=id or n.get_meta("edits",{})!=edits):
		n.free()
		n=null
	if not n:
		n=preview_model(id,edits)
		if not n: return
		instances[key]=n
	n.transform=Transform3D(orientation,at)

func preview_model(id: String, edits: Dictionary={}) -> Node3D:
	if not ResourceLoader.exists(World.GEOMETRY % id): return null
	var n: Node3D=library._instance(id) if edits.is_empty() else preload("res://worlds/tile_edit/geometry.gd").build(id,edits)
	n.set_meta("edits",edits.duplicate(true))
	library._prepare(n,false)
	n.set_meta("asset",id)
	library.add_child(n)
	var bounds:=AABB()
	var first:=true
	for part in library._mesh_nodes(n):
		if not part.visible: continue
		var local: AABB=n.global_transform.affine_inverse()*part.global_transform*part.get_aabb()
		bounds=local if first else bounds.merge(local)
		first=false
	n.set_meta("bounds",bounds)
	return n

func update_ghost() -> void:
	var desired:=asset if tool=="Place" and category in ["Tile","Props"] else ""
	if desired!=ghost_id or ghost_edits!=placement_edits:
		ghost_edits=placement_edits.duplicate(true)
		if is_instance_valid(ghost): ghost.free()
		ghost=null
		ghost_id=desired
		if not desired.is_empty():
			ghost=preview_model(desired,placement_edits)
			if ghost:
				for mesh in library._mesh_nodes(ghost): mesh.transparency=0.45
	if is_instance_valid(ghost):
		ghost.visible=mouse_here
		ghost.position=preview_origin.call(hover_point) if preview_origin.is_valid() else hover_point
		ghost.rotation.y=deg_to_rad(placement_yaw)
	refresh_view()

func draw_overlay() -> void:
	if not doc or size.y<2: return
	var rect:=Rect2(Vector2.ZERO,size)
	var scale_factor:=size.y/view_height
	if show_grid:
		var spacing:=pow(10.0,floorf(log(maxf(1,view_height/5.0))/log(10.0)))
		var mid:=Vector3(center.x,placement_y,center.y).snapped(Vector3.ONE*spacing)
		for i in range(-15,16):
			for direction: Vector3 in [Vector3.RIGHT,Vector3.BACK]:
				var c:=mid+direction*i*spacing
				var span:=direction.cross(Vector3.UP)*15*spacing
				var a:=c-span
				var b:=c+span
				var plane:=Plane(-camera.basis.z,camera.position-camera.basis.z*camera.near*2)
				if not plane.is_point_over(a) and not plane.is_point_over(b): continue
				if not plane.is_point_over(a): a=plane.intersects_segment(a,b)
				elif not plane.is_point_over(b): b=plane.intersects_segment(a,b)
				overlay.draw_line(to_screen(a),to_screen(b),Color(0.77,0.89,0.91,0.16))
	var route: Array=doc.data.layout.route
	if show_route and route.size()>0:
		var line:=PackedVector2Array()
		for point in route:
			var position3d:=Doc.vector(point)
			if camera.is_position_behind(position3d):
				if line.size()>1: overlay.draw_polyline(line,Color("#72e8be"),2.0,true)
				line.clear()
				continue
			line.append(to_screen(position3d))
		if line.size()>1: overlay.draw_polyline(line,Color("#72e8be"),2.0,true)
		if category=="Waypoint" or scale_factor>1.8:
			for pt in line:
				if rect.has_point(pt): overlay.draw_circle(pt,2.7,Color("#cefdee"))
	if show_props:
		for id: String in doc.data.layout.markers:
			if id in Doc.CATALOG.data.props: continue
			var tint:=Color("#ffc66c") if id.ends_with("Start_Object") or id=="FinishLine_Object" else Color("#74c7ff")
			for row in doc.data.layout.markers[id]:
				if camera.is_position_behind(Doc.vector(row)): continue
				var v:=to_screen(Doc.vector(row))
				if rect.has_point(v): overlay.draw_circle(v,3 if id.ends_with("_Object") else 3.8,tint)
	if rectangle:
		var box:=Rect2(press_at,latest_mouse-press_at).abs()
		overlay.draw_rect(box,Color(0.25,0.7,0.9,0.18))
		overlay.draw_rect(box,Color.SKY_BLUE,false,1)
	for item in items:
		if not doc.valid(item) or camera.is_position_behind(doc.position_of(item)): continue
		var p:=to_screen(doc.position_of(item))
		overlay.draw_arc(p,8,0,TAU,20,Color("#ffc259"),2,true)
	if mouse_here and tool=="Place":
		var pt: Vector3=preview_origin.call(hover_point) if preview_origin.is_valid() else hover_point
		var p:=to_screen(pt)
		overlay.draw_line(p-Vector2(8,0),p+Vector2(8,0),Color.WHITE,1)
		overlay.draw_line(p-Vector2(0,8),p+Vector2(0,8),Color.WHITE,1)
	if dragging and press_at.distance_to(get_local_mouse_position())>3:
		var dst:=to_screen(drag_destination(get_local_mouse_position()))
		overlay.draw_line(to_screen(drag_origin),dst,Color("#ffcc68"),2)
		overlay.draw_circle(dst,5,Color("#ffcc68"))

func drag_destination(mouse: Vector2) -> Vector3:
	var diff:=from_screen(mouse)-from_screen(press_at)
	var pos:=drag_origin+diff
	if snap_size>0:
		pos.x=snappedf(pos.x,snap_size)
		pos.z=snappedf(pos.z,snap_size)
	return pos

func hit_model(node: Node3D, origin: Vector3, direction: Vector3) -> float:
	var inverse:=node.global_transform.affine_inverse()
	var bounds: AABB=node.get_meta("bounds",AABB())
	var point=bounds.intersects_ray(inverse*origin,inverse.basis*direction)
	if point is Vector3: return origin.distance_squared_to(node.global_transform*point)
	return INF

func pick(mouse: Vector2) -> Dictionary:
	var uv:=mouse*Vector2(viewport3d.size)/size.max(Vector2.ONE)
	var ray:=camera.project_ray_normal(uv)
	var eye:=camera.global_position
	var nearest:=INF
	var best:=11.0
	var found: Dictionary={}
	if category=="Waypoint" and show_route:
		for i in doc.data.layout.route.size():
			if doc.properties(Doc.key("Waypoint",i)).get("locked",false): continue
			var d:=mouse.distance_to(to_screen(Doc.vector(doc.data.layout.route[i])))
			if d<best:
				best=d
				found=Doc.key("Waypoint",i)
	if not found.is_empty(): return found
	if show_props:
		for id: String in doc.data.layout.markers:
			var rows: Array=doc.data.layout.markers[id]
			for i in rows.size():
				var item:=Doc.key("Marker",i,id)
				if doc.properties(item).get("locked",false): continue
				var node=instances.get(id+str(i))
				if is_instance_valid(node):
					var distance:=hit_model(node,eye,ray)
					if distance<nearest:
						nearest=distance
						found=item
					continue
				var d:=mouse.distance_to(to_screen(Doc.vector(rows[i])))
				if nearest==INF and d<best and not camera.is_position_behind(Doc.vector(rows[i])):
					best=d
					found=Doc.key("Marker",i,id)
	if not found.is_empty(): return found
	best=INF
	for i in doc.data.layout.tiles.size():
		var tile: Array=doc.data.layout.tiles[i]
		if doc.properties(Doc.key("Tile",i)).get("locked",false): continue
		var base:=Doc.vector(tile[1])
		var basis:=Doc.tile_basis(tile)
		var intersection=Plane(basis.y,base).intersects_ray(eye,ray)
		if not intersection is Vector3: continue
		var diff:Vector3=basis.inverse()*(intersection-base)
		var distance:=eye.distance_squared_to(intersection)
		if absf(diff.x)<=125 and absf(diff.z)<=125 and distance<best:
			best=distance
			found=Doc.key("Tile",i)
	return found

func selection_center() -> Vector3:
	var sum:=Vector3.ZERO
	for item in items:
		if doc.valid(item): sum+=doc.position_of(item)
	return sum/maxi(1,items.size())

func is_in_box(item: Dictionary, box: Rect2) -> bool:
	if doc.properties(item).get("locked",false): return false
	var pos: Vector3=doc.position_of(item)
	return not camera.is_position_behind(pos) and box.grow(2.0).has_point(to_screen(pos))

func in_box(box: Rect2) -> Array:
	var result: Array=[]
	for i in doc.data.layout.tiles.size():
		var item:=Doc.key("Tile",i)
		if is_in_box(item,box): result.append(item)
	if show_props:
		for id in doc.data.layout.markers:
			for i in doc.data.layout.markers[id].size():
				var item:=Doc.key("Marker",i,id)
				if is_in_box(item,box): result.append(item)
	if category=="Waypoint" and show_route:
		for i in doc.data.layout.route.size():
			var item:=Doc.key("Waypoint",i)
			if is_in_box(item,box): result.append(item)
	return result

func begin_axis(index: int) -> void:
	active_axis=index
	pivot=selection_center()
	group_delta=Vector3.ZERO
	group_turn=Basis.IDENTITY
	preview_rows.clear()
	for item in doc.expanded_selection(items):
		var key: String="t"+str(item.index) if item.kind=="Tile" else str(item.get("id",""))+str(item.index)
		if item.kind!="Waypoint" and instances.has(key): preview_rows[key]=instances[key].transform

func drag_axis(mouse: Vector2) -> void:
	var axis: Vector3=gizmo.AXES[active_axis]
	if gizmo.rotate:
		var plane:=Plane(axis,pivot)
		var points: Array=[]
		for cursor: Vector2 in [press_at,mouse]:
			var px:=cursor*Vector2(viewport3d.size)/size.max(Vector2.ONE)
			var point=plane.intersects_ray(camera.project_ray_origin(px),camera.project_ray_normal(px))
			if point is Vector3 and point.distance_to(pivot)>0.001: points.append(pivot.direction_to(point))
		var angle: float=points[0].signed_angle_to(points[1],axis) if points.size()==2 else (mouse.x-press_at.x)*0.01
		group_turn=Basis(axis,angle)
	else:
		var projected:=to_screen(pivot+axis*gizmo.scale.x)-to_screen(pivot)
		var amount:=(mouse-press_at).dot(projected)*gizmo.scale.x/maxf(1,projected.length_squared())
		group_delta=axis*(snappedf(amount,snap_size) if snap_size>0 else amount)
	for key in preview_rows:
		var old: Transform3D=preview_rows[key]
		instances[key].transform=Transform3D(group_turn*old.basis,pivot+group_turn*(old.origin-pivot)+group_delta)
	refresh_view()

func _gui_input(event: InputEvent) -> void:
	if not doc: return
	if event is InputEventMouseButton:
		grab_focus()
		var mouse: Vector2=event.position
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN:
				if not event.pressed: return
				var step:=camera.basis.z*(1.0 if event.button_index==MOUSE_BUTTON_WHEEL_DOWN else -1.0)*fly_speed*0.5
				center+=Vector2(step.x,step.z)
				orbit_height+=step.y
				refresh_camera()
			MOUSE_BUTTON_RIGHT:
				orbit=event.pressed
				pan=orbit
			MOUSE_BUTTON_LEFT:
				if event.pressed:
					press_at=mouse
					latest_mouse=mouse
					additive=event.shift_pressed or event.ctrl_pressed
					if tool=="Select":
						var axis:=gizmo.hit(mouse,to_screen) if not additive else -1
						if axis>=0:
							begin_axis(axis)
						else:
							var hit:=pick(mouse)
							if additive or hit.is_empty(): rectangle=true
							else:
								if not items.has(hit): selected.emit(hit)
								drag_origin=doc.position_of(selection)
								dragging=true
					else: map_clicked.emit(from_screen(mouse,true),event.shift_pressed)
				else:
					if active_axis>=0:
						drag_axis(mouse)
						active_axis=-1
						if group_delta!=Vector3.ZERO or group_turn!=Basis.IDENTITY: transformed.emit(group_delta,group_turn)
						else: sync()
						preview_rows.clear()
					elif rectangle:
						rectangle=false
						var list: Array=items.duplicate() if additive else []
						var hits:=in_box(Rect2(press_at,mouse-press_at).abs()) if mouse.distance_to(press_at)>3 else [pick(mouse)]
						for hit in hits:
							if not doc.valid(hit): continue
							if list.has(hit):
								if hits.size()==1: list.erase(hit)
							else: list.append(hit)
						group_selected.emit(list)
					elif dragging and mouse.distance_to(press_at)>3 and doc.valid(selection):
						moved.emit(selection,drag_destination(mouse))
					dragging=false
					refresh_view()
		accept_event()
	elif event is InputEventMouseMotion:
		latest_mouse=event.position
		if active_axis>=0:
			drag_axis(event.position)
			accept_event()
			return
		if orbit:
			var eye:=camera.position
			orbit_yaw-=event.relative.x*0.008
			orbit_pitch=clampf(orbit_pitch+event.relative.y*0.008,-1.52,1.52)
			var look:=Vector3(sin(orbit_yaw)*cos(orbit_pitch),sin(orbit_pitch),cos(orbit_yaw)*cos(orbit_pitch))
			var at:=eye-look*view_height
			center=Vector2(at.x,at.z)
			orbit_height=at.y
			refresh_camera()
		if tool=="Select" and not pan and not dragging and not rectangle: highlight_at(event.position)
		hover_point=from_screen(event.position,true)
		hovered.emit(hover_point)
		update_ghost()

func highlight_at(mouse: Vector2) -> void:
	var next: Node3D
	if mouse_here:
		var hit:=pick(mouse)
		if hit.get("kind")=="Marker": next=instances.get(str(hit.id)+str(hit.index))
	if is_instance_valid(highlight) and next==highlight: return
	if is_instance_valid(highlight):
		for part in library._mesh_nodes(highlight): part.material_overlay=null
	highlight=next
	if is_instance_valid(highlight):
		for part in library._mesh_nodes(highlight): part.material_overlay=highlight_material

func set_environment_preview(on: bool) -> void:
	if is_instance_valid(preview_sky): preview_sky.free()
	preview_sky=null
	for child in viewport3d.get_children():
		if child is WorldEnvironment: child.environment=child.get_meta("neutral",child.environment) if not on else null
		if child is DirectionalLight3D: child.visible=not on
	if on:
		var world:=World.new()
		preview_sky=world
		viewport3d.add_child(world)
		world.night=doc.data.environment.get("night",false)
		world._environment(doc.data.environment)
