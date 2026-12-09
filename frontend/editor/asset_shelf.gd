extends ItemList

var author

func _get_tooltip(at: Vector2) -> String:
	var i:=get_item_at_position(at,true)
	return get_item_text(i) if i>=0 else ""

func _make_custom_tooltip(asset: String) -> Object:
	var preview:=VBoxContainer.new()
	var title:=Label.new()
	title.text=asset
	preview.add_child(title)
	var container:=SubViewportContainer.new()
	container.custom_minimum_size=Vector2(150,100)
	preview.add_child(container)
	var view:=SubViewport.new()
	view.own_world_3d=true
	view.size=Vector2i(150,100)
	container.add_child(view)
	var pivot:=Node3D.new()
	view.add_child(pivot)
	var preset:Dictionary=author.presets.items.get(asset,{}) if author.map.category=="Tile" and author.tile_tabs.current_tab==1 else {}
	var model=author.map.library._instance(asset) if preset.is_empty() else preload("res://worlds/tile_edit/geometry.gd").build(preset.base,preset.edits)
	if model:
		author.map.library._prepare(model,false)
		pivot.add_child(model)
		var bounds:=AABB()
		var first:=true
		for part in author.map.library._mesh_nodes(model):
			if not part.visible: continue
			var b: AABB=part.global_transform*part.get_aabb() if part.is_inside_tree() else relative_pose(part,pivot)*part.get_aabb()
			bounds=b if first else bounds.merge(b)
			first=false
		model.position-=bounds.get_center()
		var cam:=Camera3D.new()
		view.add_child(cam)
		cam.position=Vector3(0.5,0.45,1).normalized()*maxf(1.0,bounds.size.length()*1.1)
		cam.basis=Basis.looking_at(-cam.position)
		cam.far=maxf(4000.0,cam.position.length()*3.0)
		var sun:=DirectionalLight3D.new()
		sun.rotation_degrees=Vector3(-55,-25,0)
		view.add_child(sun)
		preview.ready.connect(func(): pivot.create_tween().set_loops().tween_property(pivot,"rotation:y",TAU,5.0).from(0.0))
	else:
		var art: String="res://race/art/"+asset.get_slice("_",0)+".png"
		if ResourceLoader.exists(art):
			var icon:=Sprite3D.new()
			icon.texture=load(art)
			icon.pixel_size=1.0/maxf(icon.texture.get_width(),icon.texture.get_height())
			pivot.add_child(icon)
		else:
			var marker:=MeshInstance3D.new()
			var arrow:=PrismMesh.new()
			arrow.size=Vector3(0.7,0.48,1.0)
			marker.mesh=arrow
			pivot.add_child(marker)
		var cam:=Camera3D.new()
		view.add_child(cam)
		cam.position=Vector3(0,0.7,1.15)
		cam.basis=Basis.looking_at(-cam.position)
		var sun:=DirectionalLight3D.new()
		view.add_child(sun)
		sun.rotation.x=-0.5
		preview.ready.connect(func():pivot.create_tween().set_loops().tween_property(pivot,"rotation:y",TAU,5.0).from(0.0))
	return preview

func relative_pose(node: Node3D,parent: Node3D) -> Transform3D:
	var pose:=Transform3D.IDENTITY
	while node!=parent and node!=null:
		pose=node.transform*pose
		node=node.get_parent_node_3d()
	return pose
