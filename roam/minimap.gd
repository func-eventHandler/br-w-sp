extends TextureRect

const ORIGINS := {"City":Vector2(-665,-416),"Jungle":Vector2(-1916,-1666),"Desert":Vector2(-789,-615),"Snow":Vector2(-1114,-113),"Industrial":Vector2(-164,-665)}
const WIDTH := 2048.0 * 1.87
var player
var region := "City"
var markers: Array = []
var world_markers: Array = []
var peer_markers := {}
var round_players: Array=[]
var expanded := false
var paint := Control.new()
var facing := 0.0
var icons: Dictionary
var icon_atlas: Texture2D
var border: Texture2D

func setup(id: String, driver, dots: Array) -> void:
	icons = Campaign.read_table("res://campaign/data/minimap_icons.json")
	icon_atlas = load("res://roam/art/MiniMapMarker_Texture.png")
	border = load("res://roam/art/MiniMapBorder_Texture.png")
	region = id
	player = driver
	world_markers = dots.filter(func(item): return item.get("type","") != "pickup")
	markers = world_markers
	texture = load("res://roam/art/MiniMap%s_Texture.png" % id)
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shader_mat := ShaderMaterial.new()
	shader_mat.shader = preload("res://roam/minimap.gdshader")
	shader_mat.set_shader_parameter("mask_image",load("res://roam/art/MiniMapCircle_Texture.png"))
	material = shader_mat
	add_child(paint)
	paint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	paint.draw.connect(draw_icons)
	set_expanded(false)

func set_expanded(value: bool) -> void:
	expanded = value
	position = Vector2(209,34) if value else Vector2(662,312)
	size = Vector2(382,382) if value else Vector2(128,128)
	material.set_shader_parameter("overview",expanded)
	paint.size = size

func uv(pos: Vector3) -> Vector2:
	var normalized: Vector2 = (Vector2(pos.x,-pos.z) - ORIGINS[region])/WIDTH
	return Vector2(normalized.x,1.0-normalized.y)

func _process(_delta: float) -> void:
	if not is_visible_in_tree() or not is_instance_valid(player):
		return
	var camera := get_viewport().get_camera_3d()
	var forward: Vector3 = -camera.global_basis.z if camera else -player.global_basis.z
	if player.accepts_player_input() and Input.is_action_pressed("look_back"):
		forward = -forward
	facing = atan2(forward.x,-forward.z)
	material.set_shader_parameter("center_uv",uv(player.global_position))
	material.set_shader_parameter("angle",facing)
	paint.queue_redraw()

func draw_icons() -> void:
	if not is_instance_valid(player):
		return
	var center := size * 0.5
	if not expanded:
		var diameter := size * 512.0/520.0
		paint.draw_texture_rect(border,Rect2(center-diameter*0.5,diameter),false)
	var visible_markers: Array = []
	if not round_players.is_empty():
		for id in peer_markers:
			if id in round_players or str(id).begins_with("minigame_"): visible_markers.append(peer_markers[id])
	else: visible_markers=markers + peer_markers.values()
	for item in visible_markers:
		if item.get("type","") == "pickup" or not item.get("visible",true):
			continue
		var p: Vector3 = item.pos
		var v := Vector2(p.x-player.global_position.x,p.z-player.global_position.z)
		# Medium-priority special missions become visible at twice the 225 m rim.
		if not expanded and str(item.get("id","")).begins_with("SpecialMission") and v.length_squared() > 450*450:
			continue
		var here := uv(p) * size if expanded else center + (v.rotated(-facing) * size.x/520).limit_length(size.x * 225 / 520)
		var icon := str(item.get("type","Red"))
		var id := str(item.get("id",""))
		match icon:
			"pickup":
				icon = str(item.art)
				if icon.begins_with("Ticket"):
					icon = "TicketMaster"
			"event":
				icon = "DailyChallenge" if id == "DailyChallenge" else ("BossEnd" if id.begins_with("BossEnd") else "SpecialMission")
			"travel": icon = id.get_slice("To",1) + "Entrance"
			"switch": icon = "SwitchTo" + id.get_slice("To",1)
		if icons.has(icon):
			draw_icon(icon,here,(1.35 if item.get("large",false) else 1.0)*(16 if expanded else 128.0*96.0/520.0))
		else:
			paint.draw_circle(here,2.4,item.color)
	var here := uv(player.global_position)*size if expanded else center
	if not expanded:
		draw_icon("North",center + Vector2(0,-size.y*225.0/520.0).rotated(-facing),128.0*96.0/520.0)
	if expanded:
		paint.draw_set_transform(here,atan2(-player.global_basis.z.x,player.global_basis.z.z))
		draw_icon("Player",Vector2.ZERO,19)
		paint.draw_set_transform(Vector2.ZERO)
	else:
		draw_icon("Player",here,128.0*96.0/520.0)

func draw_icon(id: String, pos: Vector2, width: float) -> void:
	var rect: Array = icons[id]
	var atlas_size := icon_atlas.get_size()
	var source := Rect2(Vector2(rect[0],rect[1])*atlas_size,Vector2(rect[2],rect[3])*atlas_size)
	paint.draw_texture_rect_region(icon_atlas,Rect2(pos-Vector2.ONE*width*0.5,Vector2.ONE*width),source)
