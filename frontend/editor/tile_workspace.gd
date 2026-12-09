extends PanelContainer

const Recipe:=preload("res://worlds/tile_edit/recipe.gd")
const Parts:=preload("res://worlds/tile_edit/parts.gd")
const View:=preload("tile_view.gd")
var editor
var uid:String
var tile:String
var edits:Dictionary
var mode:="Move"
var view:=View.new()
var tabs:=TabContainer.new()
var list:=ItemList.new()
var catalog:=ItemList.new()
var filter:=LineEdit.new()
var donors:=OptionButton.new()
var donor_filter:=LineEdit.new()
var add_pending:=false
var donor_id:=""
var selected:=""
var group:Array=[]
var show_collision:=false
var title:=Label.new()
var note:=Label.new()
var route_choice:=OptionButton.new()
var width_list:=ItemList.new()
var width:=SpinBox.new()
var station:=SpinBox.new()
var radius:=SpinBox.new()
var strength:=SpinBox.new()
var grip:=SpinBox.new()
var surface:=OptionButton.new()
var tools_menu:=OptionButton.new()
var fields:Dictionary={}
var no_signal:=false
var preset_dialog:=ConfirmationDialog.new()
var preset_name:=LineEdit.new()
var overwrite:=ConfirmationDialog.new()
var before: Array=[]
var after: Array=[]
var preview:=SubViewport.new()
var preview_root:=Node3D.new()
var preview_cam:=Camera3D.new()

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var body:=VBoxContainer.new()
	add_child(body)
	var bar:=HBoxContainer.new()
	body.add_child(bar)
	title.text=tile
	title.size_flags_horizontal=SIZE_EXPAND_FILL
	title.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	bar.add_child(title)
	for name in ["Move","Rotate","Scale","Raise","Lower","Road width"]:tools_menu.add_item(name)
	bar.add_child(tools_menu)
	tools_menu.item_selected.connect(func(i):set_mode(tools_menu.get_item_text(i)))
	bar.add_child(editor.button("Undo",undo))
	bar.add_child(editor.button("Redo",redo))
	bar.add_child(editor.button("Save to Custom tiles…",func():preset_name.text=tile;preset_dialog.popup_centered(Vector2i(320,95));preset_name.grab_focus();preset_name.select_all()))
	bar.add_child(editor.button("Done",func():editor.leave_tile_workspace()))
	var row:=HBoxContainer.new()
	row.size_flags_vertical=SIZE_EXPAND_FILL
	body.add_child(row)
	view.studio=self
	view.doc=editor.doc
	view.size_flags_horizontal=SIZE_EXPAND_FILL
	view.fly_speed=editor.map.fly_speed
	view.fast_speed=editor.map.fast_speed
	row.add_child(view)
	tabs.custom_minimum_size.x=238
	row.add_child(tabs)
	var pieces:=tab("Pieces")
	filter.placeholder_text="Find a piece"
	pieces.add_child(filter)
	filter.text_changed.connect(func(_t):fill_list(list,tile,edits,filter.text,true))
	list.custom_minimum_size.y=86
	pieces.add_child(list)
	list.select_mode=ItemList.SELECT_MULTI
	list.multi_selected.connect(func(i,_on):
		if no_signal:return
		group=[]
		for n in list.get_selected_items():group.append(list.get_item_metadata(n))
		select_id(list.get_item_metadata(i) if list.is_selected(i) else (group.back() if not group.is_empty() else ""),true))
	var proxy:=CheckBox.new()
	proxy.text="Show collision pieces"
	pieces.add_child(proxy)
	proxy.toggled.connect(func(on):
		show_collision=on
		view.built_source=""
		receive(edits))
	for field in ["Position","Rotation °","Scale"]:
		editor.add_label(pieces,field)
		var axes:=HBoxContainer.new()
		pieces.add_child(axes)
		var values: Array=[]
		for axis in 3:
			var spin:=SpinBox.new()
			setup_number(spin,0.02 if field=="Scale" else -5000,50 if field=="Scale" else 5000,0.01 if field=="Scale" else 0.1)
			spin.custom_minimum_size.x=64
			spin.size_flags_horizontal=SIZE_EXPAND_FILL
			spin.prefix=["X","Y","Z"][axis]
			spin.tooltip_text=field+" "+spin.prefix
			axes.add_child(spin)
			values.append(spin)
			spin.value_changed.connect(func(_v):numeric_pose(field))
		fields[field]=values
	var actions:=HBoxContainer.new()
	pieces.add_child(actions)
	actions.add_child(editor.button("Duplicate",duplicate_part))
	actions.add_child(editor.button("Delete",delete_selected))
	actions.add_child(editor.button("Frame",view.frame_piece))
	var terrain:=tab("Road")
	add_row(terrain,"Surface",surface)
	for label in Recipe.SURFACES:surface.add_item(label)
	surface.item_selected.connect(func(i):if not no_signal: edit({"surface":Recipe.SURFACES[i]}))
	setup_number(grip,0.05,4,0.05)
	add_row(terrain,"Grip ×",grip)
	grip.value_changed.connect(func(v):if not no_signal: edit({"grip":v}))
	add_row(terrain,"Road guide",route_choice)
	for name in Recipe.CATALOG.data.tiles[tile].routes: route_choice.add_item(name)
	route_choice.item_selected.connect(func(_i):refresh_widths())
	width_list.custom_minimum_size.y=70
	terrain.add_child(width_list)
	width_list.item_selected.connect(func(i):select_id(width_list.get_item_metadata(i)))
	setup_number(station,0,100,0.1);station.value=50
	setup_number(width,0.2,4,0.05);width.value=1
	add_row(terrain,"Along road %",station)
	add_row(terrain,"Width ×",width)
	for spin:SpinBox in [station,width]:spin.value_changed.connect(func(_n):update_width())
	var width_buttons:=HBoxContainer.new()
	terrain.add_child(width_buttons)
	width_buttons.add_child(editor.button("Add width point",func():add_width(station.value/100.0)))
	width_buttons.add_child(editor.button("Remove",delete_width))
	setup_number(radius,3,125,1);radius.value=22
	setup_number(strength,0.1,60,0.5);strength.value=3
	add_row(terrain,"Brush radius (m)",radius)
	add_row(terrain,"Brush height (m)",strength)
	var library:=tab("Library")
	library.add_child(donors)
	for name in Recipe.CATALOG.data.tiles:
		donors.add_item(name)
		if name==tile:donors.select(donors.item_count-1)
	donors.item_selected.connect(func(_i):refresh_donors())
	donor_filter.placeholder_text="Find foliage, railings, buildings…"
	library.add_child(donor_filter)
	donor_filter.text_changed.connect(func(_t):refresh_donors())
	catalog.custom_minimum_size.y=110
	library.add_child(catalog)
	catalog.select_mode=ItemList.SELECT_MULTI
	catalog.multi_selected.connect(func(i,on):
		if on: donor_id=catalog.get_item_metadata(i)
		elif not catalog.get_selected_items().is_empty():donor_id=catalog.get_item_metadata(catalog.get_selected_items()[0])
		else:donor_id=""
		preview_donor())
	add_preview(library)
	library.add_child(editor.button("Place in tile",func():
		if donor_id=="":return
		set_mode("Move");add_pending=true;note.text="Click a surface to place the selected piece."))
	tabs.tab_changed.connect(func(i):if i==2 and catalog.item_count==0:refresh_donors())
	note.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	body.add_child(note)
	add_child(preset_dialog)
	preset_dialog.title="Save to Custom tiles"
	preset_dialog.ok_button_text="Save tile"
	preset_dialog.add_child(preset_name)
	preset_name.placeholder_text="Tile name"
	preset_dialog.confirmed.connect(save_preset)
	add_child(overwrite)
	overwrite.title="Replace custom tile?"
	overwrite.ok_button_text="Replace"
	overwrite.confirmed.connect(write_preset)
	receive(edits)
	view.frame_piece()
	set_mode("Move")
	view.grab_focus()

func tab(label: String) -> VBoxContainer:
	var scroll:=ScrollContainer.new()
	scroll.name=label
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)
	var box:=VBoxContainer.new()
	box.size_flags_horizontal=SIZE_EXPAND_FILL
	scroll.add_child(box)
	return box

func setup_number(spin:SpinBox,minimum:float,maximum:float,step:float):
	spin.min_value=minimum
	spin.max_value=maximum
	spin.step=step
	spin.update_on_text_changed=false

func add_row(box:Control,label:String,control:Control):
	var row:=HBoxContainer.new()
	box.add_child(row)
	editor.add_label(row,label).size_flags_horizontal=SIZE_EXPAND_FILL
	row.add_child(control)

func set_mode(name: String) -> void:
	mode=name
	add_pending=false
	for i in tools_menu.item_count:
		if tools_menu.get_item_text(i)==name:tools_menu.select(i)
	if name in ["Raise","Lower","Road width"]:tabs.current_tab=1
	view.gizmo.rebuild(name=="Rotate")
	view.refresh_view()
	match name:
		"Raise","Lower": note.text="Drag over the tile to sculpt. The road follows the brush."
		"Road width":note.text="Click the road guide to add a width point. Select a point to change its width."
		_:note.text="Click a piece to select it. Drag an axis to "+name.to_lower()+".  F frames the selection."

func receive(value: Dictionary) -> void:
	edits=value.duplicate(true)
	view.render(tile,edits)
	fill_list(list,tile,edits,filter.text,true)
	refresh_widths()
	select_id(selected,true)
	no_signal=true
	surface.select(maxi(0,Recipe.SURFACES.find(edits.get("surface","Original"))))
	grip.value=edits.get("grip",1.0)
	no_signal=false

func fill_list(widget:ItemList,source:String,recipe:Dictionary,query:String,local:bool):
	widget.clear()
	var numbers:={}
	for id in Parts.ids(source,recipe):
		if recipe.get(id,{}).get("hidden",false):continue
		var part:=Parts.resolve(source,recipe,id)
		if part.is_empty() or (str(part.mesh_name).ends_with("Collision") and (not local or not show_collision)):continue
		var group:String=part.category
		numbers[group]=numbers.get(group,0)+1
		var label:="%s %d"%[group,numbers[group]]
		if not query.is_empty() and not label.to_lower().contains(query.to_lower()):continue
		var i:=widget.add_item(label)
		widget.set_item_metadata(i,id)
		if local and id==selected:widget.select(i)
		widget.set_item_tooltip(i,"%s · %s"%[part.mesh_name,part.box.size.snapped(Vector3.ONE*0.1)])

func select_id(id: String,keep_group:=false) -> void:
	selected=id
	group=group.filter(func(k):return view.pieces.has(k)) if keep_group else []
	if view.pieces.has(id) and id not in group:group.append(id)
	view.choose(id)
	no_signal=true
	if view.pieces.has(id):
		var mi:MeshInstance3D=view.pieces[id]
		var part:=Parts.resolve(tile,edits,id)
		var mod:Dictionary=edits.get(id,{})
		var values:=[mod.get("p",Recipe.xyz(part.pivot)),mod.get("r",[0,0,0]),mod.get("s",[1,1,1])]
		var j:=0
		for field in fields:
			for i in 3:fields[field][i].value=values[j][i]
			j+=1
		list.deselect_all()
		for i in list.item_count:
			if list.get_item_metadata(i) in group:list.select(i,false)
		list.ensure_current_is_visible()
	elif id.begins_with("w_") and edits.has(id):
		station.value=edits[id][1]*100
		width.value=edits[id][2]
		for i in width_list.item_count:
			if width_list.get_item_metadata(i)==id:width_list.select(i)
	for axis in fields.values():
		for spin in axis:spin.editable=view.pieces.has(id)
	no_signal=false

func edit(patch: Dictionary) -> void:
	var next:=Recipe.apply(edits,patch)
	if next==edits:return
	if not Recipe.valid(next,tile):
		note.text="Edit exceeds tile limits (128 sculpt stamps, 64 width points, 192 added pieces)."
		return
	before.append([Recipe.patches(next,edits),patch.duplicate(true)])
	if before.size()>40:before.pop_front()
	after.clear()
	editor.tile_sessions.submit(uid,patch)

func history_step(stack:Array,dest:Array,reverse:bool):
	if stack.is_empty():return
	var entry:Array=stack.pop_back()
	var patch:Dictionary=entry[0 if reverse else 1].duplicate()
	var expected:Dictionary=entry[1 if reverse else 0]
	for k in patch.keys():
		if edits.get(k)!=expected.get(k):patch.erase(k)
	if not patch.is_empty():
		dest.append(entry)
		editor.tile_sessions.submit(uid,patch)

func undo():history_step(before,after,true)
func redo():history_step(after,before,false)

func toggle_piece(id:String):
	if id=="":return
	if id in group:group.erase(id)
	else:group.append(id)
	select_id(group.back() if not group.is_empty() else "",true)

func edit_group_pose(record: Dictionary):
	var patch:={selected:record}
	var part:=Parts.resolve(tile,edits,selected)
	var old:Dictionary=edits.get(selected,{})
	var pivot:=Recipe.vec(old.get("p",Recipe.xyz(part.pivot)))
	var shift:=Recipe.vec(record.get("p",Recipe.xyz(pivot)))-pivot
	var rotation:=Basis.from_euler(Recipe.vec(record.get("r",[0,0,0]))*PI/180)*Basis.from_euler(Recipe.vec(old.get("r",[0,0,0]))*PI/180).inverse()
	var scale:=Recipe.vec(record.get("s",[1,1,1]))/Recipe.vec(old.get("s",[1,1,1]))
	for id in group:
		if id==selected:continue
		var copy:Dictionary=edits.get(id,{}).duplicate(true)
		var other:=Parts.resolve(tile,edits,id)
		var p:=Recipe.vec(copy.get("p",Recipe.xyz(other.pivot)))
		copy.p=Recipe.xyz(pivot+shift+rotation*((p-pivot)*scale))
		if not rotation.is_equal_approx(Basis.IDENTITY):copy.r=Recipe.xyz((rotation*Basis.from_euler(Recipe.vec(copy.get("r",[0,0,0]))*PI/180)).get_euler()*180/PI)
		if not scale.is_equal_approx(Vector3.ONE):copy.s=Recipe.xyz((Recipe.vec(copy.get("s",[1,1,1]))*scale).clamp(Vector3.ONE*0.02,Vector3.ONE*50))
		patch[id]=copy
	edit(patch)

func numeric_pose(field:String):
	if no_signal or not view.pieces.has(selected):return
	var record:Dictionary=edits.get(selected,{}).duplicate(true)
	var values:Array=fields[field].map(func(s):return s.value)
	record[{"Position":"p","Rotation °":"r","Scale":"s"}[field]]=values
	edit_group_pose(record)

func store_pose(xf:Transform3D):
	if not view.pieces.has(selected):return
	var part:=Parts.resolve(tile,edits,selected)
	var record:Dictionary=edits.get(selected,{}).duplicate(true)
	var p:Vector3=Recipe.vec(record.p) if record.has("p") else part.pivot
	if mode=="Move":record.p=Recipe.xyz(p+xf.origin-view.original.origin)
	elif mode=="Rotate":
		var delta:=xf.basis.orthonormalized()*view.original.basis.orthonormalized().inverse()
		var base:=Basis.from_euler(Recipe.vec(record.get("r",[0,0,0]))*PI/180)
		record.r=Recipe.xyz((delta*base).get_euler()*180/PI)
	else:record.s=Recipe.xyz((Recipe.vec(record.get("s",[1,1,1]))*xf.basis.get_scale()/view.original.basis.get_scale()).clamp(Vector3.ONE*0.02,Vector3.ONE*50))
	edit_group_pose(record)

func duplicate_part():
	if not view.pieces.has(selected):return
	var patch:={}
	var copied: Array=[]
	for id in group:
		var part:=Parts.resolve(tile,edits,id)
		var item:Dictionary=edits.get(id,{}).duplicate(true)
		item.source=item.get("source",tile);item.part=item.get("part",id)
		item.p=Recipe.xyz((Recipe.vec(item.p) if item.has("p") else Vector3(part.pivot))+Vector3.RIGHT*3)
		var next:=Recipe.token("i_")
		patch[next]=item
		copied.append(next)
	group=copied
	selected=copied.back()
	edit(patch)

func delete_selected():
	if not view.pieces.has(selected):return
	var patch:={}
	for id in group:
		var entry:Dictionary=edits.get(id,{}).duplicate()
		entry.hidden=true
		patch[id]=null if id.begins_with("i_") else entry
	selected=""
	group=[]
	edit(patch)

func refresh_donors():
	fill_list(catalog,donors.get_item_text(donors.selected),{},donor_filter.text,false)
	donor_id=catalog.get_item_metadata(0) if catalog.item_count>0 else ""
	if donor_id!="":catalog.select(0)
	preview_donor()

func add_preview(box):
	var holder:=SubViewportContainer.new()
	holder.custom_minimum_size.y=90
	holder.stretch=true
	holder.mouse_filter=Control.MOUSE_FILTER_IGNORE
	box.add_child(holder);holder.add_child(preview)
	preview.own_world_3d=true
	preview.add_child(preview_root);preview.add_child(preview_cam)
	preview.render_target_update_mode=SubViewport.UPDATE_WHEN_VISIBLE

func preview_donor():
	for c in preview_root.get_children():c.free()
	if donor_id=="":return
	var source:=donors.get_item_text(donors.selected)
	var root:=View.Geometry.build(source,{},true,donor_id)
	view.library._prepare(root,false)
	preview_root.add_child(root)
	if root.get_child_count()==0:return
	var m:MeshInstance3D=root.get_child(0)
	m.position=Vector3.ZERO
	var ext:=m.get_aabb().size.length()
	preview_cam.position=Vector3(0.7,0.5,1).normalized()*maxf(2,ext*1.1)
	preview_cam.look_at(Vector3.ZERO)

func place_donor(at:Vector3):
	var source:=donors.get_item_text(donors.selected)
	var part:Dictionary=Parts.library(source).get(donor_id,{})
	if part.is_empty():return
	var ids:Array=[]
	for i in catalog.get_selected_items():ids.append(catalog.get_item_metadata(i))
	if donor_id not in ids:ids=[donor_id]
	var library:=Parts.library(source)
	var bounds:AABB=part.box
	for id in ids:bounds=bounds.merge(library[id].box)
	var anchor:=bounds.get_center()
	anchor.y=bounds.position.y
	var patch:={}
	group=[]
	for id in ids:
		var next:=Recipe.token("i_")
		patch[next]={"source":source,"part":id,"p":Recipe.xyz(at+Vector3(library[id].pivot)-anchor)}
		group.append(next)
	selected=group.back()
	add_pending=false
	edit(patch)
	tabs.current_tab=0

func sculpt(points:Array):
	var patch:={}
	for p:Vector3 in points:
		patch[Recipe.token("b_")]=[snappedf(p.x,0.01),snappedf(p.z,0.01),radius.value,strength.value*(1 if mode=="Raise" else -1)]
	edit(patch)

func guide() -> PackedVector3Array:
	if route_choice.selected<0:return PackedVector3Array()
	return Recipe.route(tile,route_choice.get_item_text(route_choice.selected))

func refresh_widths():
	width_list.clear()
	view.width_markers.clear()
	if route_choice.selected<0:return
	var path:=guide()
	var warp:=View.Geometry.Warp.new()
	warp.configure(tile,edits)
	var curve:=Curve3D.new()
	for p in path:curve.add_point(p)
	for id in edits:
		if not id.begins_with("w_") or edits[id][0]!=route_choice.get_item_text(route_choice.selected):continue
		var v:Array=edits[id]
		var i:=width_list.add_item("%.1f%%     ×%.2f"%[v[1]*100,v[2]])
		width_list.set_item_metadata(i,id)
		if curve.point_count>1:
			var pos:=curve.sample_baked(curve.get_baked_length()*v[1])
			view.width_markers[id]=pos+warp.offset(pos)
	view.refresh_view()

func add_width(t:float):
	if route_choice.selected<0:note.text="This tile has no authored road guide.";return
	var lane:=route_choice.get_item_text(route_choice.selected)
	for id in edits:
		if id.begins_with("w_") and edits[id][0]==lane and absf(edits[id][1]-t)<0.001:select_id(id);return
	selected=Recipe.token("w_")
	edit({selected:[lane,t,width.value]})

func width_point(at:Vector3):add_width(Recipe.nearest(guide(),at).t)
func update_width():
	if not no_signal and selected.begins_with("w_") and edits.has(selected):
		edit({selected:[edits[selected][0],station.value/100.0,width.value]})
func delete_width():
	if selected.begins_with("w_") and edits.has(selected):
		var id:=selected;selected="";edit({id:null})

func save_preset():
	if editor.presets.items.has(preset_name.text.strip_edges()):
		overwrite.dialog_text="Replace “%s” in your Custom tiles library?"%preset_name.text.strip_edges()
		overwrite.popup_centered()
	else:write_preset()

func write_preset():
	var index:int=editor.doc.find_tile(uid)
	if index<0:return
	var issue:String=editor.presets.store_tile(preset_name.text,tile,edits,editor.doc.data.layout.tiles[index][2],route_choice.get_item_text(route_choice.selected) if route_choice.selected>=0 else "")
	note.text=issue if issue!="" else "Saved “%s” to Tiles → Custom tiles."%preset_name.text.strip_edges()

func _unhandled_key_input(ev:InputEvent):
	if not is_visible_in_tree() or not ev is InputEventKey or not ev.pressed or ev.echo or get_viewport().gui_get_focus_owner() is LineEdit:return
	match ev.keycode:
		KEY_F:view.frame_piece()
		KEY_DELETE:delete_selected()
		KEY_D:
			if not ev.ctrl_pressed:return
			duplicate_part()
		KEY_Z:
			if not ev.ctrl_pressed:return
			if ev.shift_pressed:redo()
			else:undo()
		KEY_ESCAPE:
			if add_pending:set_mode("Move")
			else:editor.leave_tile_workspace()
		_:return
	get_viewport().set_input_as_handled()
