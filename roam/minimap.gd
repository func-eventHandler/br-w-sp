extends TextureRect

const ORIGINS := {"City":Vector2(-665,-416),"Jungle":Vector2(-1916,-1666),"Desert":Vector2(-789,-615),"Snow":Vector2(-1114,-113),"Industrial":Vector2(-164,-665)}
const WIDTH := 2048.0 * 1.87
const RoamSpace := preload("res://worlds/roam_space.gd")
const Casino := preload("res://roam/casino/casino.gd")
## Same reach as world_rules.gd's neutral casino area
const CASINO_RADIUS := 450.0
## In the seamless world positions are converted to the current region's original coordinates.
var seamless := false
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
## Casino island's own icon (temporary art, not in the marker atlas)
var island_icon: Texture2D = preload("res://roam/art/CasinoIsland_Icon.png")
## Region shields ride the rim like the north icon, pointing the way to each neighbouring region.
## Shield opacity per region; the area the player is in and the one they came from.
var shield_alpha := {}
var here_area := ""
var came_from := ""
## Last position the player had in each area (points back to where you came from)
var last_seen := {}
const SHIELD_FADE := 1.5     # opacity per second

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

func set_region(id: String) -> void:
	region = id
	texture = load("res://roam/art/MiniMap%s_Texture.png" % id)

func local(pos: Vector3) -> Vector3:
	return RoamSpace.to_local(region,pos) if seamless else pos

## Heading offset between the world and the region's minimap art (only Snow is turned).
func map_yaw() -> float:
	return RoamSpace.yaw(region) if seamless else 0.0

func set_expanded(value: bool) -> void:
	expanded = value
	position = Vector2(209,34) if value else Vector2(662,312)
	size = Vector2(382,382) if value else Vector2(128,128)
	material.set_shader_parameter("overview",expanded)
	paint.size = size

func uv(pos: Vector3) -> Vector2:
	pos = local(pos)
	var normalized: Vector2 = (Vector2(pos.x,-pos.z) - ORIGINS[region])/WIDTH
	return Vector2(normalized.x,1.0-normalized.y)

func _process(delta: float) -> void:
	if not is_visible_in_tree() or not is_instance_valid(player):
		return
	var camera := get_viewport().get_camera_3d()
	var forward: Vector3 = -camera.global_basis.z if camera else -player.global_basis.z
	if player.accepts_player_input() and Input.is_action_pressed("look_back"):
		forward = -forward
	facing = atan2(forward.x,-forward.z)
	if seamless:
		_track_area(delta)
	material.set_shader_parameter("center_uv",uv(player.global_position))
	material.set_shader_parameter("angle",facing + map_yaw())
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
	if here_area == "":
		here_area = area(player.global_position)
	for item in visible_markers:
		if item.get("type","") == "pickup" or not item.get("visible",true):
			continue
		if not shown_here(item, here_area):
			continue
		var p: Vector3 = item.pos
		var v := Vector2(p.x-player.global_position.x,p.z-player.global_position.z)
		if expanded and seamless and v.length_squared() > 2500.0 * 2500.0:
			continue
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
		if icon == "island":
			var w := 13.0 if expanded else 128.0*96.0/520.0*0.8
			paint.draw_texture_rect(island_icon,Rect2(here-Vector2.ONE*w*0.5,Vector2.ONE*w),false)
		elif icons.has(icon):
			draw_icon(icon,here,(1.35 if item.get("large",false) else 1.0)*(16 if expanded else 128.0*96.0/520.0))
		else:
			paint.draw_circle(here,2.4,item.color)
	var here := uv(player.global_position)*size if expanded else center
	if seamless:
		_draw_shields(center, here)
	if not expanded:
		draw_icon("North",center + Vector2(0,-size.y*225.0/520.0).rotated(-facing),128.0*96.0/520.0)
	if expanded:
		paint.draw_set_transform(here,atan2(-player.global_basis.z.x,player.global_basis.z.z) + map_yaw())
		draw_icon("Player",Vector2.ZERO,19)
		paint.draw_set_transform(Vector2.ZERO)
	else:
		draw_icon("Player",here,128.0*96.0/520.0)

## The region (or "Casino" for the casino island and Sunshine City) a world position is in.
func area(pos: Vector3) -> String:
	if not seamless:
		return region
	if Casino.neutral(pos, CASINO_RADIUS):
		return "Casino"
	return RoamSpace.region_at(pos)

## In the seamless world only the current region's markers show; region shields are drawn on the
## rim by _draw_shields instead of at their markers. Mission dots, peers and
## anything without a type always show.
func shown_here(item: Dictionary, here_area: String) -> bool:
	if item.get("no_map", false):
		return false
	if not seamless or not item.has("type") or not item.has("id"):
		return true
	match str(item.type):
		"travel", "island":
			return false      # drawn as rim shields (_draw_shields)
	if not item.has("area"):
		item.area = area(item.pos)
	return item.area == here_area

## Follows which area the player is in and fades the rim shields: the neighbours of the current
## area (and the casino island, from anywhere else) fade in, the current area's own fades out.
func _track_area(delta: float) -> void:
	var now := area(player.global_position)
	if here_area == "":
		delta = 1.0 / SHIELD_FADE     # first frame: shields start fully shown
	elif now != here_area:
		came_from = here_area
	here_area = now
	last_seen[now] = player.global_position
	var wanted := neighbours(now)
	if came_from != "" and came_from != now and not came_from in wanted:
		wanted.append(came_from)
	for key in wanted:
		if not shield_alpha.has(key):
			shield_alpha[key] = 0.0
	for key in shield_alpha.keys():
		var goal := 1.0 if key in wanted else 0.0
		shield_alpha[key] = move_toward(float(shield_alpha[key]), goal, delta * SHIELD_FADE)

## True while flying: shields then show every bordering region, pointing at its centre.
func flying() -> bool:
	return str(Campaign.state.body) == "Helicopter"

## Areas bordering `of`. On the ground: the regions its road crossings lead to. In the air, or
## from the casino island: every region whose ground touches it. The casino island counts as a
## neighbour of every region.
func neighbours(of: String) -> Array:
	var out: Array = []
	if of == "Casino" or flying():
		out = _bordering().get(of, []).duplicate()
		if of != "Casino":
			out.append("Casino")
		return out
	for item in world_markers:
		if str(item.get("type", "")) == "travel" and str(item.id).get_slice("To", 0) == of:
			var to := str(item.id).get_slice("To", 1)
			if not to in out:
				out.append(to)
	if of != "Casino":
		out.append("Casino")
	return out

## Where a neighbour's shield points: the nearest crossing point on that region's side of a
## border with the current area (falling back to this side's), the casino island's centre, or else
## the last place the player was in that area.
func shield_target(key: String) -> Variant:
	if key == "Casino":
		return Casino.ROAM_ORIGIN
	if here_area == "Casino" or flying():
		return centre(key)
	for id in [key + "To" + here_area, here_area + "To" + key]:
		var found: Variant = _nearest_crossing(id)
		if found != null:
			return found
	return centre(key)

## Which regions touch which, from the seamless world's region grid; the casino island borders
## the regions within CASINO_RADIUS + 300 m of its centre. Built once.
var _borders := {}
func _bordering() -> Dictionary:
	if not _borders.is_empty():
		return _borders
	var grid: Dictionary = RoamSpace.DATA.data.grid
	var codes: Dictionary = grid.codes
	var rows: Array = grid.rows
	var add := func(a: String, b: String) -> void:
		if a == b:
			return
		if not _borders.has(a):
			_borders[a] = []
		if not b in _borders[a]:
			_borders[a].append(b)
	for z in rows.size():
		var row: String = rows[z]
		for x in row.length():
			var here_code := str(codes.get(row[x], ""))
			if x + 1 < row.length():
				var right := str(codes.get(row[x + 1], ""))
				add.call(here_code, right)
				add.call(right, here_code)
			if z + 1 < rows.size() and x < str(rows[z + 1]).length():
				var below := str(codes.get(str(rows[z + 1])[x], ""))
				add.call(here_code, below)
				add.call(below, here_code)
	var reach := CASINO_RADIUS + 300.0
	var step := float(grid.cell)
	var y := -reach
	while y <= reach:
		var x := -reach
		while x <= reach:
			if Vector2(x, y).length() <= reach:
				var code := RoamSpace.region_at(Casino.ROAM_ORIGIN + Vector3(x, 0.0, y))
				add.call("Casino", code)
			x += step
		y += step
	return _borders

## Middle of a region: the average of its own markers (shops, safe house, events, switches).
var _centres := {}
func centre(key: String) -> Variant:
	if _centres.has(key):
		return _centres[key]
	var sum := Vector3.ZERO
	var count := 0
	for item in world_markers:
		if str(item.get("type", "")) in ["travel", "island", ""]:
			continue
		if not item.has("area"):
			item.area = area(item.pos)
		if item.area == key:
			sum += item.pos
			count += 1
	if count == 0:
		return last_seen.get(key, null)
	_centres[key] = sum / count
	return _centres[key]

func _nearest_crossing(id: String) -> Variant:
	var best: Variant = null
	var best_d := INF
	for item in world_markers:
		if str(item.get("type", "")) == "travel" and str(item.id) == id:
			var d: float = player.global_position.distance_squared_to(item.pos)
			if d < best_d:
				best_d = d
				best = item.pos
	return best

func _draw_shields(center: Vector2, here: Vector2) -> void:
	var width := 13.0 if expanded else 128.0*96.0/520.0*0.8
	for key: String in shield_alpha:
		var alpha: float = shield_alpha[key]
		if alpha <= 0.01:
			continue
		var target: Variant = shield_target(key)
		if target == null:
			continue
		var at: Vector2
		if expanded:
			# on the edge of the map, in the crossing's direction from the player
			var dir: Vector2 = uv(target) * size - here
			if dir.length_squared() < 0.01:
				continue
			var reach := INF
			for axis in 2:
				if absf(dir[axis]) > 0.0001:
					var edge := (size[axis] - width * 0.6 if dir[axis] > 0.0 else width * 0.6) - here[axis]
					reach = minf(reach, edge / dir[axis])
			at = here + dir * maxf(reach, 0.0)
		else:
			var v := Vector2(target.x - player.global_position.x, target.z - player.global_position.z)
			if v.length_squared() < 0.01:
				continue
			at = center + v.normalized().rotated(-facing) * size.x * 225.0 / 520.0
		var tint := Color(1.0, 1.0, 1.0, alpha)
		var rect := Rect2(at - Vector2.ONE * width * 0.5, Vector2.ONE * width)
		if key == "Casino":
			paint.draw_texture_rect(island_icon, rect, false, tint)
		elif icons.has(key + "Entrance"):
			var cell: Array = icons[key + "Entrance"]
			var atlas_size := icon_atlas.get_size()
			paint.draw_texture_rect_region(icon_atlas, rect, Rect2(Vector2(cell[0], cell[1]) * atlas_size, Vector2(cell[2], cell[3]) * atlas_size), tint)

func draw_icon(id: String, pos: Vector2, width: float) -> void:
	var rect: Array = icons[id]
	var atlas_size := icon_atlas.get_size()
	var source := Rect2(Vector2(rect[0],rect[1])*atlas_size,Vector2(rect[2],rect[3])*atlas_size)
	paint.draw_texture_rect_region(icon_atlas,Rect2(pos-Vector2.ONE*width*0.5,Vector2.ONE*width),source)
