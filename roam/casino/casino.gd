extends Node3D
## No Power casino resort: an island in the open sea between the Desert and the Jungle.
## Boats tie up at the long pier, where the Casino*To* markers swap the boat for a car. A
## palm-lined boulevard runs to a fountain roundabout and the casino, which is built to be driven
## through: a wide entrance, a drive-up bay at the roulette wheel and an outside ramp to the roof.
## Behind it stand the hotel tower (helipad on top) and the pool deck; yachts are moored at the pier.
## Geometry is generated here, except the palms (worlds/geometry/CasinoPalms.glb). Seamless world only.

const Kit := preload("res://roam/casino/mesh_kit.gd")
const Roulette := preload("res://roam/casino/roulette.gd")
const Blackjack := preload("res://roam/casino/blackjack.gd")
const Slots := preload("res://roam/casino/slots.gd")
const MoneyWheel := preload("res://roam/casino/money_wheel.gd")
const Races := preload("res://roam/casino/races.gd")
const Poker := preload("res://roam/casino/poker.gd")
const RoamSpace := preload("res://worlds/roam_space.gd")
const SHADER := preload("res://roam/casino/casino.gdshader")
const NemesisSign := preload("res://roam/casino/nemesis_sign.gd")
## Island centre in the seamless world: open sea between the Desert and the Jungle, out toward
## the ocean. The pier (local -Z) points back at the Jungle.
const ROAM_ORIGIN := Vector3(2950.0, 0.0, 450.0)
const PIER_END := -300.0
const ROUNDABOUT := Vector3(0.0, 0.0, -112.0)
const DECK := 2.0
const ROOF := 14.0
const SIGN_TOP := ROOF + 12.0
## The casino hall: big enough for six vehicles of any size round each table, so players in a
## shared session can see each other at the tables. The front (z = HALL_Z0) keeps the entrance.
const HALL_X := 66.0
const HALL_Z0 := -40.0
const HALL_Z1 := 106.0
## Hotel tower roof (see _tower) and the helipad on it.
const TOWER_TOP := 118.0
const TOWER_Z := 124.0
const HELIPAD := Vector3(0.0, TOWER_TOP + 3.25, TOWER_Z + 17.0)
## Lawn spot just past the roof ramp, east of the casino, where a car swaps for the helicopter.
const HELI_GROUND := Vector3(HALL_X + 24.0, DECK + 0.1, 26.0)
## Table games: blackjack and the money wheel in the front row, hold'em and roulette at the back,
## the slot machine at the end of the centre aisle. Each table's seat bays come from its script.
const BLACKJACK := Vector3(-36.0, DECK + 0.12, 6.0)
const BIG_SIX := Vector3(44.0, DECK + 0.12, 6.0)
const POKER := Vector3(-34.0, DECK + 0.12, 72.0)
const WHEEL := Vector3(34.0, DECK + 0.12, 72.0)
const SLOTS := Vector3(0.0, DECK + 0.12, 98.0)
## Every table's dealer: a Petite XS in its pink livery.
const DEALER_CAR := "PetiteXs"
const DEALER_SKIN := 4
const RACES := Vector3(150.0, DECK, -20.0)
## Burnin' Rubber 1's Sunshine City (worlds/geometry/Br1Sunshine.glb) joins the island on its east
## side, turned round so its bridge loop runs out to sea. merge_roam.py places the tile with these
## numbers (offset from ROAM_ORIGIN; the track keeps BR1's water 5 m down).
const SUNSHINE_AT := Vector3(445.0, 5.0, 0.0)
const SUNSHINE_YAW := 180.0
## Sunshine City's land and bridges in world XZ, kept free of trespassing like the island itself.
const SUNSHINE_AREA := Rect2(3240.0, 180.0, 560.0, 640.0)
## How Sunshine City joins the island, in this node's frame, written by tools/br1/sunshine_link.py
## from the converted track: a neck of land from the east lawn to Sunshine's west beach, the road
## across it to the roundabout, and the tunnel through Sunshine's ridge that BR1 left blocked
## (it runs from the city's south avenue to the beach road facing the island). The Sunshine Cup
## lay-by sits beside the road on the neck.
const SUNSHINE_LINK := "res://roam/casino/sunshine_link.json"
const TUNNEL_WALL := Color(0.62, 0.62, 0.66)
const TUNNEL_LIGHT := Color(1.0, 0.86, 0.55)

const GOLD := Color(0.86, 0.66, 0.26)
const CARPET := Color(0.42, 0.06, 0.09)
const WALL_OUT := Color(0.96, 0.93, 0.86)
const MARBLE := Color(0.97, 0.95, 0.90)
const GLASS := Color(0.20, 0.36, 0.48)
const WATER := Color(0.20, 0.72, 0.95)
## Tints of Sunshine City's grass and sand on the island's unlit ground
const LAWN := Color(1.05, 1.05, 1.05)
const BEACH := Color(1.05, 1.05, 1.05)
const WALL_IN := Color(0.20, 0.10, 0.26)
const CEILING := Color(0.10, 0.07, 0.14)
const PINK := Color(1.0, 0.25, 0.72)
const CYAN := Color(0.25, 0.9, 1.0)

var material: ShaderMaterial
var roulette
var sign_show
## Marker id (without _Marker) -> the game played there.
var games := {}
## sunshine_link.json (empty when the file is missing)
var link := {}

## Where the island sits in the loaded world, or [] when this world does not contain it.
## The separate Jungle level's sea does not reach the island, so it exists only in the seamless world.
## True on the casino island, its causeway and Sunshine City (world position).
static func neutral(at: Vector3, radius: float) -> bool:
	return Vector2(at.x - ROAM_ORIGIN.x, at.z - ROAM_ORIGIN.z).length() < radius 		or SUNSHINE_AREA.has_point(Vector2(at.x, at.z))

static func placement(seamless: bool, _region: String) -> Array:
	if seamless:
		return [Transform3D(Basis.IDENTITY, ROAM_ORIGIN)]
	return []

func setup(world, pose: Transform3D) -> void:
	name = "Casino"
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	transform = pose
	material = ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter("atlas", load("res://worlds/textures/WorldStreet_Texture.png"))
	material.set_shader_parameter("sun_sand", load("res://worlds/textures/Br1SunshineSand_Texture.png"))
	material.set_shader_parameter("sun_grass", load("res://worlds/textures/Br1SunshineSidewalk_Texture.png"))
	material.set_shader_parameter("night", world.night)
	var kit := Kit.new()
	if FileAccess.file_exists(SUNSHINE_LINK):
		link = JSON.parse_string(FileAccess.get_file_as_string(SUNSHINE_LINK))
	_island(kit)
	_pier(kit)
	_plaza(kit)
	_building(kit)
	_tower(kit)
	_pool(kit)
	_yachts(kit)
	_lamps(kit)
	_race_path(kit)
	if not link.is_empty():
		_sunshine_land(kit)
		_sunshine_road(kit)
		_sunshine_tunnel(kit)
		_far_seal(kit)
	_palms(world)
	roulette = _game(Roulette, WHEEL, "CasinoRoulette")
	_game(Blackjack, BLACKJACK, "CasinoBlackjack")
	_game(MoneyWheel, BIG_SIX, "CasinoBigSix")
	_game(Poker, POKER, "CasinoPoker")
	_game(Slots, SLOTS, "CasinoSlots")
	_game(Races, RACES, "CasinoRaces")
	_seat_bays(kit)
	_add_solid(kit.commit())
	_signs()
	sign_show = NemesisSign.new()
	add_child(sign_show)
	sign_show.setup(Vector3(0.0, SIGN_TOP + 0.5, -33.0), Rect2(0.0, ROOF + 1.0, 27.0, 11.0), -40.62)
	_dealers()
	_floor_signs()
	# Markers use the world's naming, so locations.gd and roam.gd treat them like any other.
	var markers := {
		"CasinoBoatToCar_Marker": Transform3D(Basis.IDENTITY, Vector3(16.0, 0.0, PIER_END + 4.0)),
		"CasinoBoatFromCar_Marker": Transform3D(Basis.IDENTITY, Vector3(16.0, 0.0, PIER_END + 4.0)),
		"CasinoCarFromBoat_Marker": Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, DECK + 0.1, PIER_END + 10.0)),
		"CasinoCarToBoat_Marker": Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, DECK + 0.1, PIER_END + 10.0)),
		# where the island's icon sits on the minimap (no trigger)
		"CasinoIsland_Marker": Transform3D(Basis.IDENTITY, Vector3(0.0, DECK, 0.0)),
		"CasinoSlots_Marker": Transform3D(Basis(Vector3.UP, PI), SLOTS + Vector3(0.0, 0.0, -8.5)),
		"CasinoRaces_Marker": Transform3D(Basis(Vector3.UP, -PI * 0.5), RACES + Races.BAY + Vector3(0.0, 0.1, 0.0)),
		# helipad on the hotel roof <-> the plaza beside the casino
		"CasinoCarToHelicopter_Marker": Transform3D(Basis.IDENTITY, HELI_GROUND),
		"CasinoCarFromHelicopter_Marker": Transform3D(Basis.IDENTITY, HELI_GROUND),
		"CasinoHelicopterFromCar_Marker": Transform3D(Basis.IDENTITY, HELIPAD + Vector3.UP * 0.3),
		"CasinoHelicopterToCar_Marker": Transform3D(Basis.IDENTITY, HELIPAD + Vector3.UP * 0.3),
	}
	if not link.is_empty():
		# the Sunshine Cup, a special mission like the others; its briefing looks across the lay-by
		# at Sunshine City
		markers["SpecialMissionSunshine_Marker"] = Transform3D(Basis(Vector3.UP, atan2(_pad_along().x, _pad_along().z)), _pad() + Vector3(0.0, 0.1, 0.0))
		var eye := _pad() - _pad_side() * 13.0 + _pad_along() * 9.0 + Vector3.UP * 5.0
		# turned aside so the parked car stands beside the briefing card, not behind it
		markers["SpecialMissionSunshine_Camera"] = Transform3D(Basis.IDENTITY, eye).looking_at(_pad() + Vector3.UP * 3.0).rotated_local(Vector3.UP, deg_to_rad(30.0))
	# one marker per seat bay: Casino<Game>Seat<n>
	for id: String in games:
		var game: Node3D = games[id]
		var spots: Array[Transform3D] = game.seat_spots()
		for i in spots.size():
			markers["%sSeat%d_Marker" % [id, i + 1]] = game.transform * spots[i]
	for key: String in markers:
		world.markers[key] = [pose * markers[key]]

func _game(script: GDScript, at: Vector3, id: String) -> Node3D:
	var game: Node3D = script.new()
	game.name = id.trim_prefix("Casino")
	add_child(game)
	game.position = at
	game.build(material)
	games[id] = game
	return game

## Hanging signs over the floor games.
func _floor_signs() -> void:
	for sign_spec in [["BLACKJACK", BLACKJACK + Vector3(-6.0, 9.2, 0.0), PI * 0.5], ["BIG SIX", BIG_SIX + Vector3(0.0, 12.0, 0.0), -PI * 0.5],
			["HOLD'EM", POKER + Vector3(0.0, 10.0, 0.0), PI], ["ROULETTE", WHEEL + Vector3(0.0, 10.5, 0.0), PI]]:
		var board := Label3D.new()
		board.text = sign_spec[0]
		board.font = preload("res://frontend/fonts/Bebas.ttf")
		board.font_size = 120
		board.pixel_size = 0.02
		board.modulate = Color(1.0, 0.82, 0.35)
		board.shaded = false
		board.outline_size = 0
		board.double_sided = true
		add_child(board)
		board.position = sign_spec[1]
		board.rotation.y = sign_spec[2]

## Painted bays on the carpet round each table: gold side lines, a stop bar at the front and the
## seat number, sized for the widest and longest vehicles.
const BAY_WIDTH := 7.0
const BAY_LENGTH := 16.0
func _seat_bays(k) -> void:
	for id: String in games:
		var game: Node3D = games[id]
		var spots: Array[Transform3D] = game.seat_spots()
		for i in spots.size():
			var spot: Transform3D = game.transform * spots[i]
			var along := spot.basis * Vector3.BACK      # from the table outward
			var side := spot.basis * Vector3.RIGHT
			var front := spot.origin - along * 3.0
			var y := DECK + 0.125
			k.paint(GOLD, -1, 0.35)
			for edge: float in [-1.0, 1.0]:
				var a := front + side * edge * BAY_WIDTH * 0.5
				_flat_strip(k, a, a + along * BAY_LENGTH, 0.25, y)
			_flat_strip(k, front + side * BAY_WIDTH * 0.5, front - side * BAY_WIDTH * 0.5, 0.45, y)
			var number := Label3D.new()
			number.text = str(i + 1)
			number.font = preload("res://frontend/fonts/Bebas.ttf")
			number.font_size = 200
			number.pixel_size = 0.02
			number.modulate = Color(1.0, 0.82, 0.35)
			number.shaded = false
			number.outline_size = 0
			add_child(number)
			number.position = Vector3(front.x, y + 0.02, front.z) + along * 2.2
			number.basis = Basis.looking_at(-along, Vector3.UP) * Basis(Vector3.RIGHT, -PI * 0.5)

## A thin flat strip on the floor from a to b.
func _flat_strip(k, a: Vector3, b: Vector3, width: float, y: float) -> void:
	var d := Vector3(b.x - a.x, 0.0, b.z - a.z).normalized()
	var n := Vector3(d.z, 0.0, -d.x) * width * 0.5
	k.quad(Vector3(a.x, y, a.z) + n, Vector3(b.x, y, b.z) + n, Vector3(b.x, y, b.z) - n, Vector3(a.x, y, a.z) - n, Vector3.UP)

## A pink Petite XS parked as the dealer at every table that has one.
func _dealers() -> void:
	for id: String in games:
		var game: Node3D = games[id]
		if game.has_dealer():
			Poker.park_vehicle(game, DEALER_CAR, DEALER_SKIN, game.dealer_spot())

func _add_solid(mesh: ArrayMesh) -> void:
	var view := MeshInstance3D.new()
	view.mesh = mesh
	view.material_override = material
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(view)
	var body := StaticBody3D.new()
	body.set_collision_layer_value(18, true)
	view.add_child(body)
	var shape := mesh.create_trimesh_shape()
	shape.backface_collision = true
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)

# ------------------------------------------------------------------ Sunshine City link
## Ground of the neck (sunshine_link.json grid) at a position, or -INF outside the grid.
func _link_ground(p: Vector3) -> float:
	var grid: Dictionary = link.grid
	var step: float = grid.step
	var fx := (p.x - float(grid.x0)) / step
	var fz := (p.z - float(grid.z0)) / step
	var nx := int(grid.nx)
	var nz := int(grid.nz)
	if fx < 0.0 or fz < 0.0 or fx >= nx - 1 or fz >= nz - 1:
		return -INF
	var i := int(fx)
	var j := int(fz)
	var h: Array = grid.h
	var a := lerpf(float(h[j * nx + i]), float(h[j * nx + i + 1]), fx - i)
	var b := lerpf(float(h[(j + 1) * nx + i]), float(h[(j + 1) * nx + i + 1]), fx - i)
	return lerpf(a, b, fz - j)

## The neck's lawn and beaches. Cells the island or Sunshine's own ground already cover are left out.
func _sunshine_land(k) -> void:
	var grid: Dictionary = link.grid
	var step: float = grid.step
	var nx := int(grid.nx)
	var h: Array = grid.h
	var x0: float = grid.x0
	var z0: float = grid.z0
	var cells: Array = grid.cells
	for j in cells.size():
		var row: String = cells[j]
		for i in row.length():
			var kind := row[i]
			if kind == ".":
				continue
			if kind == "g":
				k.paint(LAWN, Kit.SUN_GRASS, 0.0, 1.0)
			else:
				k.paint(BEACH, Kit.SUN_SAND, 0.0, 1.0)
			var xa := x0 + i * step
			var za := z0 + j * step
			k.quad(Vector3(xa, h[j * nx + i], za), Vector3(xa + step, h[j * nx + i + 1], za),
				Vector3(xa + step, h[(j + 1) * nx + i + 1], za + step), Vector3(xa, h[(j + 1) * nx + i], za + step), Vector3.UP)

func _vec(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))

## Unit vector across a path at point i (to the left of travel), flat.
func _across(points: Array, i: int) -> Vector3:
	var a := _vec(points[maxi(i - 1, 0)])
	var b := _vec(points[mini(i + 1, points.size() - 1)])
	var d := Vector3(b.x - a.x, 0.0, b.z - a.z).normalized()
	return Vector3(d.z, 0.0, -d.x)

## Lay-by centre, at road height.
func _pad() -> Vector3:
	return _vec(link.pad)

## Direction of travel past the lay-by, toward the roundabout.
func _pad_along() -> Vector3:
	var a: Array = link.pad_along
	return Vector3(float(a[0]), 0.0, float(a[1])).normalized()

## Flat unit vector from the road toward the lay-by.
func _pad_side() -> Vector3:
	var a := _pad_along()
	var s := Vector3(a.z, 0.0, -a.x)
	var pad := _pad()
	var best := INF
	var foot := Vector3.ZERO
	for point in link.road:
		var q := _vec(point)
		var d := Vector2(q.x - pad.x, q.z - pad.z).length()
		if d < best:
			best = d
			foot = q
	if s.dot(pad - foot) < 0.0:
		s = -s
	return s

## Lay-by distance from the road's centre line to its own centre.
func _pad_offset() -> float:
	var pad := _pad()
	var best := INF
	var q := Vector2(pad.x, pad.z)
	var points: Array = link.road
	for i in points.size() - 1:
		var a := Vector2(float(points[i][0]), float(points[i][2]))
		var b := Vector2(float(points[i + 1][0]), float(points[i + 1][2]))
		var t := clampf((q - a).dot(b - a) / maxf((b - a).length_squared(), 0.001), 0.0, 1.0)
		best = minf(best, q.distance_to(a + (b - a) * t))
	return best

## The road from the tunnel portal to the roundabout: asphalt, gold kerbs, lamps, the walled
## trench it climbs out of, and the lay-by.
func _sunshine_road(k) -> void:
	var points: Array = link.road
	var half: float = link.road_half
	var pad := _pad()
	var along := _pad_along()
	var side_dir := _pad_side()
	var lamp_spots: Array[Vector3] = []
	var run := 0.0
	var along_run := 0.0
	for i in points.size() - 1:
		var a := _vec(points[i])
		var b := _vec(points[i + 1])
		var na := _across(points, i) * half
		var nb := _across(points, i + 1) * half
		k.paint(Color.WHITE, Kit.ASPHALT, 0.0, half * 2.0)
		k.strip(a, b - a, along_run, half)
		k.prism([a + na, b + nb, b - nb, a - na], minf(a.y, b.y) - 0.6)
		k.strip_off()
		along_run += Vector2(b.x - a.x, b.z - a.z).length()
		# gold kerbs, open where the lay-by meets the road
		var by_pad := absf((a - pad).dot(along)) < 17.0 and absf((a - pad).dot(side_dir)) < 30.0
		var deep: bool = i < (link.trench as Array).size()
		k.paint(GOLD, -1, 0.3)
		for side: float in [1.0, -1.0]:
			if by_pad and na.dot(side_dir) * side > 0.0 and absf((a - pad).dot(along)) < 15.0:
				continue
			var ia := a + na * side
			var ib := b + nb * side
			var oa := a + na * side * (1.0 + 0.6 / half)
			var ob := b + nb * side * (1.0 + 0.6 / half)
			k.prism([ia + Vector3.UP * 0.2, ib + Vector3.UP * 0.2, ob + Vector3.UP * 0.2, oa + Vector3.UP * 0.2], minf(a.y, b.y) - 0.4)
		run += a.distance_to(b)
		if run >= 30.0 and a.x > 80.0 and not deep and not by_pad:
			run = 0.0
			var side_sign := 1.0 if lamp_spots.size() % 2 == 0 else -1.0
			lamp_spots.append(a + _across(points, i) * (half + 2.2) * side_sign)
	_trench(k, half)
	for at in lamp_spots:
		var base := Vector3(at.x, maxf(_ground(at), at.y - 0.3), at.z)
		k.paint(GOLD, -1, 0.15)
		k.column(base, 0.14, base.y, base.y + 6.5, 6)
		k.box(base + Vector3(-0.3, 0.0, -0.3), base + Vector3(0.3, 0.5, 0.3))
		k.paint(Color(1.0, 0.92, 0.7), -1, 1.0)
		k.box(base + Vector3(-0.35, 6.5, -0.35), base + Vector3(0.35, 7.3, 0.35))
	# lay-by for the Sunshine Cup, open to the road, gold rails round its other three sides
	var near := _pad_offset() - half
	var far := 9.0
	var length := 32.0
	var c := pad + side_dir * (far - near) * 0.5
	var width := near + far
	k.paint(Color.WHITE, Kit.PLAIN_ASPHALT, 0.0, 1.0)
	k.strip(c, along, 0.0, 0.0)
	_turned_box(k, c, along, length, width, pad.y - 0.8, pad.y)
	k.strip_off()
	# parking bays along the far rail
	k.paint(Color(0.85, 0.85, 0.82))
	for i in 7:
		_turned_box(k, pad + along * (i - 3) * 5.0 + side_dir * (far - 3.2), along, 0.16, 6.0, pad.y, pad.y + 0.012)
	k.paint(GOLD, -1, 0.3)
	_turned_box(k, pad + side_dir * (far + 0.4), along, length + 1.6, 0.8, pad.y - 0.8, pad.y + 0.7)
	for end: float in [1.0, -1.0]:
		_turned_box(k, c + along * (length * 0.5 + 0.4) * end + side_dir * 1.0, along, 0.8, width - 2.0, pad.y - 0.8, pad.y + 0.7)

## Retaining walls either side of the road where it runs below the lawn, with a coping on top.
func _trench(k, half: float) -> void:
	var points: Array = link.trench
	if points.size() < 2:
		return
	for i in points.size() - 1:
		var a := _vec(points[i])
		var b := _vec(points[i + 1])
		var ta := float(points[i][3])
		var tb := float(points[i + 1][3])
		var na := _across(points, i)
		var nb := _across(points, i + 1)
		for side: float in [1.0, -1.0]:
			var ia := a + na * (half + 0.6) * side
			var ib := b + nb * (half + 0.6) * side
			var oa := a + na * (half + 1.2) * side
			var ob := b + nb * (half + 1.2) * side
			var la := a + na * (half + 4.8) * side
			var lb := b + nb * (half + 4.8) * side
			var low := minf(a.y, b.y) - 0.4
			k.paint(TUNNEL_WALL, Kit.CONCRETE, 0.0, 4.0)
			k.prism([Vector3(ia.x, ta, ia.z), Vector3(ib.x, tb, ib.z), Vector3(ob.x, tb, ob.z), Vector3(oa.x, ta, oa.z)], low)
			# coping out over the lawn's edge, a little proud of it
			k.paint(Color(0.72, 0.71, 0.68), Kit.CONCRETE, 0.0, 4.0)
			k.prism([Vector3(oa.x, ta, oa.z), Vector3(ob.x, tb, ob.z), Vector3(lb.x, tb, lb.z), Vector3(la.x, ta, la.z)], low)
			k.paint(GOLD, -1, 0.3)
			k.prism([Vector3(ia.x, ta + 0.25, ia.z), Vector3(ib.x, tb + 0.25, ib.z), Vector3(ob.x, tb + 0.25, ob.z), Vector3(oa.x, ta + 0.25, oa.z)], minf(ta, tb))

## A box turned to `along` (flat unit vector), centred on `c` across its length and width.
func _turned_box(k, c: Vector3, along: Vector3, length: float, width: float, y0: float, y1: float) -> void:
	var a := along * length * 0.5
	var s := Vector3(along.z, 0.0, -along.x) * width * 0.5
	var t := Vector3(c.x, y1, c.z)
	k.prism([t - a - s, t + a - s, t + a + s, t - a + s], y0)

## The opened bore: a 4 m concrete tube with a light strip, from BR1's lining under the avenue
## through the ridge and under the beach road to a portal in the trench on the neck.
func _sunshine_tunnel(k) -> void:
	var points: Array = link.tunnel
	var up := Vector3.UP * float(link.tunnel_height)
	var wall := 0.5
	var lit := 0.0
	var floor_run := 0.0
	for i in points.size() - 1:
		var a := _vec(points[i])
		var b := _vec(points[i + 1])
		var na := _across(points, i)
		var nb := _across(points, i + 1)
		var wa := float(points[i][3])
		var wb := float(points[i + 1][3])
		# floor, dark asphalt with a yellow centre line
		k.paint(Color(0.55, 0.55, 0.58), Kit.ASPHALT, 0.0, 14.0)
		k.strip(a, b - a, floor_run, 7.0)
		k.quad(a + na * wa, b + nb * wb, b - nb * wb, a - na * wa, Vector3.UP)
		k.strip_off()
		floor_run += Vector2(b.x - a.x, b.z - a.z).length()
		k.paint(Color(0.95, 0.75, 0.15), -1, 0.1)
		k.quad(a + na * 0.12 + Vector3.UP * 0.01, b + nb * 0.12 + Vector3.UP * 0.01, b - nb * 0.12 + Vector3.UP * 0.01, a - na * 0.12 + Vector3.UP * 0.01, Vector3.UP)
		for side: float in [1.0, -1.0]:
			var ia := a + na * wa * side
			var ib := b + nb * wb * side
			var oa := a + na * (wa + wall) * side
			var ob := b + nb * (wb + wall) * side
			k.paint(TUNNEL_WALL, Kit.CONCRETE, 0.0, 4.0)
			k.quad(ia, ib, ib + up, ia + up, -na * side)
			k.quad(oa, ob, ob + up, oa + up, na * side)
			# light strips along the top of both walls, in 6 m runs
			if lit < 6.0:
				k.paint(TUNNEL_LIGHT, -1, 1.0)
				var la := ia + up - Vector3.UP * 0.35 - na * side * 0.02
				var lb := ib + up - Vector3.UP * 0.35 - nb * side * 0.02
				k.quad(la, lb, lb + Vector3.UP * 0.2, la + Vector3.UP * 0.2, -na * side)
		# roof: ceiling inside, a slab on top for the few places the ridge does not cover
		var ra := a + up
		var rb := b + up
		k.paint(Color(0.30, 0.30, 0.33), Kit.CONCRETE, 0.0, 4.0)
		k.quad(ra + na * (wa + wall), rb + nb * (wb + wall), rb - nb * (wb + wall), ra - na * (wa + wall), Vector3.DOWN)
		k.paint(TUNNEL_WALL, Kit.CONCRETE, 0.0, 4.0)
		var lift := Vector3.UP * 0.5
		k.quad(ra + na * (wa + wall) + lift, rb + nb * (wb + wall) + lift, rb - nb * (wb + wall) + lift, ra - na * (wa + wall) + lift, Vector3.UP)
		for side: float in [1.0, -1.0]:
			k.quad(ra + na * (wa + wall) * side, rb + nb * (wb + wall) * side, rb + nb * (wb + wall) * side + lift, ra + na * (wa + wall) * side + lift, na * side)
		lit = fmod(lit + a.distance_to(b), 10.0)
	# BR1's portal is a little taller and narrower than the tunnel: a lintel and two posts close the
	# slots between them (the tube's first ring is cut up to 0.45 m askew, so they overlap it)
	var start := _vec(points[0])
	var front := start.z - 0.5
	k.paint(TUNNEL_WALL, Kit.CONCRETE, 0.0, 4.0)
	k.box(Vector3(start.x - 8.6, start.y + up.y - 0.02, front), Vector3(start.x + 8.6, start.y + up.y + 2.0, front + 1.3), true)
	for side: float in [-1.0, 1.0]:
		k.box(Vector3(start.x + minf(side * 7.55, side * 8.6), start.y - 0.3, front + 0.1),
			Vector3(start.x + maxf(side * 7.55, side * 8.6), start.y + up.y, front + 1.2))
	# portal in the trench: head wall over the mouth and two piers
	var last := points.size() - 1
	var mouth := _vec(points[last])
	var into := (_vec(points[last - 1]) - mouth)
	into = Vector3(into.x, 0.0, into.z).normalized()
	var w := float(points[last][3])
	var top := mouth.y + up.y
	var crown := top + 1.2
	k.paint(Color(0.72, 0.71, 0.68), Kit.CONCRETE, 0.0, 4.0)
	_turned_box(k, mouth + into * 0.75, into, 1.6, (w + 2.5) * 2.0, top, crown)
	for side: float in [1.0, -1.0]:
		var pier := mouth + into * 0.75 + Vector3(into.z, 0.0, -into.x) * (w + 1.5) * side
		_turned_box(k, pier, into, 1.6, 2.0, mouth.y - 1.0, crown)
	k.paint(Color(0.95, 0.75, 0.15), -1, 0.2)
	_turned_box(k, mouth + into * -0.1, into, 0.2, (w + 2.5) * 2.0, top + 0.4, top + 0.8)

## BR1's other blocked bore, at the far end of the tube loop, ends in mid-air over the bay. The
## race closes it with an invisible wall; the open world gets a striped concrete bulkhead.
func _far_seal(k) -> void:
	var s: Array = link.far_seal
	var x: float = s[0]
	var z0: float = s[1]
	var z1: float = s[2]
	var y0: float = s[3]
	var y1: float = s[4]
	k.paint(Color(0.72, 0.71, 0.68), Kit.CONCRETE, 0.0, 4.0)
	k.box(Vector3(x, y0, z0), Vector3(x + 1.5, y1, z1))
	var stripe := 0
	var z := z0
	while z < z1:
		k.paint(Color(0.85, 0.1, 0.1) if stripe % 2 == 0 else Color(0.95, 0.95, 0.95), -1, 0.15)
		k.box(Vector3(x - 0.05, y0 + 1.0, z), Vector3(x, y0 + 1.8, minf(z + 1.0, z1)))
		z += 1.0
		stripe += 1

# ------------------------------------------------------------------ island
## Shore radius at an angle: 2.5 times the first island, gently lobed.
func _shore(angle: float) -> float:
	return 240.0 + 12.0 * sin(3.0 * angle + 0.7) + 8.0 * sin(5.0 * angle + 2.1)

## Ground height at a local position: the island or the neck to Sunshine City, whichever is higher.
func _ground(p: Vector3) -> float:
	var h := _island_ground(p)
	if not link.is_empty():
		h = maxf(h, _link_ground(p))
	return h

## The island alone: grass plateau falling to the beach and the sea floor.
func _island_ground(p: Vector3) -> float:
	var a := atan2(-p.z, p.x)
	var r := Vector2(p.x, p.z).length()
	var past := r - _shore(a)
	if past <= 0.0:
		return DECK
	var bands := _bands()
	for j in range(1, bands.size() - 1):
		var inner: Array = bands[j]
		var outer: Array = bands[j + 1]
		if past <= outer[0]:
			return lerpf(inner[1], outer[1], (past - inner[0]) / (outer[0] - inner[0]))
	return -9.0

## Rings: (offset from the shore line, height, atlas cell of the band inside it). The beach is wide
## and dry; the sea floor then drops fast so boats reach the pier head.
func _bands() -> Array:
	return [[-1.0, DECK, Kit.SUN_GRASS], [0.0, DECK, Kit.SUN_GRASS], [24.0, 1.1, Kit.SUN_SAND],
		[40.0, 0.15, Kit.SUN_SAND], [55.0, -2.5, Kit.SUN_SAND], [80.0, -7.0, Kit.SUN_SAND], [140.0, -9.0, Kit.SUN_SAND]]

func _island(k) -> void:
	var segments := 160
	var bands := _bands()
	for i in segments:
		var a := TAU * i / segments
		var b := TAU * (i + 1) / segments
		# plateau fan
		k.paint(LAWN, Kit.SUN_GRASS, 0.0, 1.0)
		k.tri(Vector3(0, DECK, 0), Kit.polar(a, _shore(a), DECK), Kit.polar(b, _shore(b), DECK))
		for j in range(1, bands.size() - 1):
			var inner: Array = bands[j]
			var outer: Array = bands[j + 1]
			k.paint(BEACH, int(outer[2]), 0.0, 1.0)
			k.quad(Kit.polar(a, _shore(a) + inner[0], inner[1]), Kit.polar(a, _shore(a) + outer[0], outer[1]),
				Kit.polar(b, _shore(b) + outer[0], outer[1]), Kit.polar(b, _shore(b) + inner[0], inner[1]))

## Long marble pier out to deep water, with curbs and a lit pier head.
func _pier(k) -> void:
	var land := -200.0
	k.paint(MARBLE, Kit.CONCRETE, 0.0, 8.0)
	k.box(Vector3(-8, -9.0, PIER_END), Vector3(8, DECK, land))
	k.paint(Color.WHITE, Kit.ASPHALT, 0.0, 14.0, Vector2(-7, 0))
	k.box(Vector3(-6.5, DECK, PIER_END + 2.0), Vector3(6.5, DECK + 0.06, land))
	k.paint(GOLD, -1, 0.3)
	for x in [-8.0, 7.2]:
		k.box(Vector3(x, DECK, PIER_END), Vector3(x + 0.8, DECK + 0.8, -236.0))
	k.box(Vector3(-8.0, DECK, PIER_END), Vector3(8.0, DECK + 0.8, PIER_END + 0.8))
	# bollards along the moorings
	for z in range(int(PIER_END) + 8, -236, 14):
		for x in [-8.6, 8.6]:
			k.paint(Color(0.15, 0.15, 0.17))
			k.box(Vector3(x - 0.35, DECK - 0.4, z - 0.35), Vector3(x + 0.35, DECK + 0.5, z + 0.35))

## Marble plaza from the boulevard to the casino, with a fountain roundabout.
func _plaza(k) -> void:
	k.paint(MARBLE, Kit.CONCRETE, 0.0, 6.0)
	k.box(Vector3(-64, DECK - 0.6, -150), Vector3(64, DECK + 0.06, 44))
	# boulevard on the island: asphalt with gold kerbs and hedges
	k.paint(Color.WHITE, Kit.ASPHALT, 0.0, 14.0, Vector2(-7, 0))
	k.box(Vector3(-8, DECK - 0.4, -200), Vector3(8, DECK + 0.08, -142))
	k.box(Vector3(-8, DECK, -84), Vector3(8, DECK + 0.08, -41))
	_roundabout(k)
	k.paint(GOLD, -1, 0.35)
	k.ring(30.0, DECK + 0.09, 30.6, DECK + 0.09, 48, 0.0, TAU, ROUNDABOUT)
	for x in [-8.6, 8.0]:
		k.box(Vector3(x, DECK, -200), Vector3(x + 0.6, DECK + 0.25, -150))
	k.paint(Color(0.45, 0.50, 0.45), Kit.SUN_GRASS, 0.0, 1.0)
	for x in [-11.5, 10.0]:
		k.box(Vector3(x, DECK, -198), Vector3(x + 1.5, DECK + 1.3, -152))
	_fountain(k)

## The carriageway round the fountain: asphalt that follows the curve, two lanes, edge lines.
func _roundabout(k) -> void:
	var segments := 64
	var y := DECK + 0.08
	for i in segments:
		var p := TAU * i / segments
		var q := TAU * (i + 1) / segments
		var middle := (p + q) * 0.5
		var along := Kit.polar(middle + PI * 0.5, 1.0, 0.0)
		k.paint(Color.WHITE, Kit.PLAIN_ASPHALT, 0.0, 1.0)
		k.strip(ROUNDABOUT + Kit.polar(middle, 22.0, 0.0), along, 22.0 * middle, 0.0)
		k.ring(14.0, y, 30.0, y, 1, p, q, ROUNDABOUT)
		k.strip_off()
		k.paint(Color(0.85, 0.85, 0.82))
		k.ring(14.6, y + 0.01, 14.8, y + 0.01, 1, p, q, ROUNDABOUT)
		k.ring(29.2, y + 0.01, 29.4, y + 0.01, 1, p, q, ROUNDABOUT)
		if i % 3 == 0:
			k.ring(21.9, y + 0.01, 22.1, y + 0.01, 1, p, q, ROUNDABOUT)

func _fountain(k) -> void:
	var c := ROUNDABOUT
	k.paint(MARBLE)
	k.wall(14.0, DECK, DECK + 0.9, 40, false, c)
	k.wall(12.8, DECK, DECK + 0.9, 40, true, c)
	k.ring(12.8, DECK + 0.9, 14.0, DECK + 0.9, 40, 0.0, TAU, c)
	k.paint(WATER, -1, 0.45)
	k.ring(0.0, DECK + 0.65, 12.8, DECK + 0.65, 40, 0.0, TAU, c)
	k.paint(MARBLE)
	k.column(c, 1.6, DECK, DECK + 3.4, 12)
	k.paint(GOLD, -1, 0.3)
	k.ring(1.6, DECK + 3.4, 5.0, DECK + 3.9, 24, 0.0, TAU, c)
	k.ring(0.0, DECK + 3.9, 5.0, DECK + 3.9, 24, 0.0, TAU, c)
	k.paint(MARBLE)
	k.column(c, 0.8, DECK + 3.9, DECK + 5.6, 10)
	k.paint(GOLD, -1, 0.6)
	k.ring(0.8, DECK + 5.6, 2.2, DECK + 5.9, 16, 0.0, TAU, c)

## Asphalt drive from the plaza's east edge to the race track paddock.
func _race_path(k) -> void:
	var bay: Vector3 = RACES + Races.BAY
	k.paint(Color.WHITE, Kit.ASPHALT, 0.0, 12.0)
	k.strip(Vector3(64.0, DECK, bay.z), Vector3.RIGHT, 0.0, 6.0)
	k.box(Vector3(64.0, DECK - 0.4, bay.z - 6.0), Vector3(bay.x - 6.0, DECK + 0.06, bay.z + 6.0))
	k.strip_off()
	k.paint(GOLD, -1, 0.35)
	for z in [bay.z - 6.6, bay.z + 6.0]:
		k.box(Vector3(64.0, DECK, z), Vector3(bay.x - 6.0, DECK + 0.25, z + 0.6))

# ------------------------------------------------------------------ resort
## Hotel tower behind the casino: glass bands between marble floor slabs, gold corners, helipad.
func _tower(k) -> void:
	var x0 := -34.0
	var x1 := 34.0
	var z0 := TOWER_Z
	var z1 := TOWER_Z + 34.0
	var top := TOWER_TOP
	# podium linking the casino's back wall to the tower
	k.paint(WALL_OUT)
	k.box(Vector3(-22, DECK, HALL_Z1), Vector3(22, ROOF + 1.0, z0))
	k.paint(GLASS, -1, 0.25)
	k.box(Vector3(x0 + 0.5, DECK, z0 + 0.5), Vector3(x1 - 0.5, top, z1 - 0.5))
	k.paint(MARBLE)
	var y := DECK + 8.0
	while y < top - 1.0:
		k.box(Vector3(x0, y, z0), Vector3(x1, y + 0.9, z1))
		y += 4.0
	k.paint(GOLD, -1, 0.25)
	for corner in [Vector2(x0, z0), Vector2(x1 - 1.6, z0), Vector2(x0, z1 - 1.6), Vector2(x1 - 1.6, z1 - 1.6)]:
		k.box(Vector3(corner.x, DECK, corner.y), Vector3(corner.x + 1.6, top + 3.0, corner.y + 1.6))
	# crown and roof
	k.box(Vector3(x0 - 0.4, top, z0 - 0.4), Vector3(x1 + 0.4, top + 3.0, z1 + 0.4))
	k.paint(Color(0.30, 0.30, 0.33))
	k.box(Vector3(x0, top + 3.0, z0), Vector3(x1, top + 3.2, z1))
	# helipad
	var pad := Vector3(HELIPAD.x, 0.0, HELIPAD.z)
	var h := HELIPAD.y
	k.paint(Color(0.16, 0.16, 0.18))
	k.ring(0.0, h, 14.0, h, 32, 0.0, TAU, pad)
	k.paint(Color(1.0, 0.82, 0.2), -1, 0.6)
	k.ring(11.5, h + 0.02, 12.5, h + 0.02, 32, 0.0, TAU, pad)
	k.box(pad + Vector3(-4.0, h, -5.0), pad + Vector3(-2.6, h + 0.04, 5.0))
	k.box(pad + Vector3(2.6, h, -5.0), pad + Vector3(4.0, h + 0.04, 5.0))
	k.box(pad + Vector3(-2.6, h, -0.7), pad + Vector3(2.6, h + 0.04, 0.7))
	k.paint(Color(0.3, 1.0, 0.4), -1, 1.0)
	for i in 16:
		var at := pad + Kit.polar(TAU * i / 16.0, 13.4, h)
		k.box(at - Vector3(0.25, 0.0, 0.25), at + Vector3(0.25, 0.35, 0.25))

## Pool deck west of the casino: marble deck, glowing pool, loungers, striped umbrellas, a bar.
func _pool(k) -> void:
	var x0 := -148.0
	var x1 := -68.0
	var z0 := -36.0
	var z1 := 58.0
	var px0 := -134.0
	var px1 := -94.0
	var pz0 := -20.0
	var pz1 := 42.0
	var top := DECK + 0.3
	k.paint(MARBLE, Kit.CONCRETE, 0.0, 4.0)
	k.box(Vector3(x0, DECK - 0.5, z0), Vector3(x1, top, pz0))
	k.box(Vector3(x0, DECK - 0.5, pz1), Vector3(x1, top, z1))
	k.box(Vector3(x0, DECK - 0.5, pz0), Vector3(px0, top, pz1))
	k.box(Vector3(px1, DECK - 0.5, pz0), Vector3(x1, top, pz1))
	k.paint(WATER, -1, 0.5)
	k.quad(Vector3(px0, DECK + 0.05, pz0), Vector3(px1, DECK + 0.05, pz0), Vector3(px1, DECK + 0.05, pz1), Vector3(px0, DECK + 0.05, pz1), Vector3.UP)
	k.paint(GOLD, -1, 0.4)
	k.box(Vector3(px0 - 0.6, top, pz0 - 0.6), Vector3(px1 + 0.6, top + 0.08, pz0))
	k.box(Vector3(px0 - 0.6, top, pz1), Vector3(px1 + 0.6, top + 0.08, pz1 + 0.6))
	# loungers and umbrellas along the east side of the pool
	var stripes := [Color(1.0, 0.35, 0.6), Color(1.0, 1.0, 1.0)]
	var z := pz0 + 2.0
	var n := 0
	while z < pz1 - 1.0:
		for x in [-89.0, -81.0]:
			k.paint(Color(0.98, 0.98, 0.96))
			k.box(Vector3(x - 1.2, top, z - 0.5), Vector3(x + 1.2, top + 0.45, z + 0.5))
			k.prism([Vector3(x + 0.6, top + 1.2, z - 0.5), Vector3(x + 1.2, top + 0.45, z - 0.5),
				Vector3(x + 1.2, top + 0.45, z + 0.5), Vector3(x + 0.6, top + 1.2, z + 0.5)], top + 0.45)
		if n % 2 == 0:
			var u := Vector3(-85.0, 0.0, z + 2.5)
			k.paint(GOLD)
			k.column(u, 0.08, top, top + 2.7, 6)
			for s in 8:
				k.paint(stripes[s % 2])
				k.ring(0.0, top + 3.0, 2.2, top + 2.3, 1, TAU * s / 8.0, TAU * (s + 1) / 8.0, u)
		z += 5.0
		n += 1
	# pool bar
	k.paint(Color(0.35, 0.18, 0.10))
	k.box(Vector3(-146.0, top, 0.0), Vector3(-141.0, top + 1.2, 20.0))
	k.paint(GOLD, -1, 0.4)
	k.box(Vector3(-146.3, top + 1.2, -0.3), Vector3(-140.7, top + 1.35, 20.3))

## Two superyachts moored either side of the pier head, past the beach shelf.
func _yachts(k) -> void:
	_yacht(k, Vector3(30.0, 0.0, -284.0), 30.0, 8.0)
	_yacht(k, Vector3(-28.0, 0.0, -288.0), 26.0, 7.0)

func _yacht(k, c: Vector3, length: float, beam: float) -> void:
	var half := length * 0.5
	var w := beam * 0.5
	# outline in XZ: stern at +Z (toward the island), bow toward the open sea
	var outline := [Vector2(c.x - w, c.z + half), Vector2(c.x + w, c.z + half), Vector2(c.x + w, c.z - half * 0.2),
		Vector2(c.x + w * 0.45, c.z - half * 0.8), Vector2(c.x, c.z - half), Vector2(c.x - w * 0.45, c.z - half * 0.8),
		Vector2(c.x - w, c.z - half * 0.2)]
	k.paint(Color(0.98, 0.98, 1.0))
	k.slab(outline, -1.5, 2.2, 0.6, -1.5)
	k.paint(Color(0.10, 0.12, 0.25))
	k.box(Vector3(c.x - w - 0.02, 0.3, c.z - half * 0.2), Vector3(c.x + w + 0.02, 0.8, c.z + half))
	k.paint(Color(0.55, 0.38, 0.22))
	k.box(Vector3(c.x - w + 0.4, 2.2, c.z + half * 0.55), Vector3(c.x + w - 0.4, 2.3, c.z + half - 0.3))
	# superstructure: two decks with dark glass bands
	k.paint(Color(0.97, 0.97, 0.98))
	k.box(Vector3(c.x - w * 0.75, 2.2, c.z - half * 0.35), Vector3(c.x + w * 0.75, 4.6, c.z + half * 0.5))
	k.paint(Color(0.12, 0.16, 0.22), -1, 0.15)
	k.box(Vector3(c.x - w * 0.77, 3.1, c.z - half * 0.33), Vector3(c.x + w * 0.77, 4.1, c.z + half * 0.48))
	k.paint(Color(0.97, 0.97, 0.98))
	k.box(Vector3(c.x - w * 0.55, 4.6, c.z - half * 0.2), Vector3(c.x + w * 0.55, 6.6, c.z + half * 0.25))
	k.paint(Color(0.12, 0.16, 0.22), -1, 0.15)
	k.box(Vector3(c.x - w * 0.57, 5.3, c.z - half * 0.18), Vector3(c.x + w * 0.57, 6.1, c.z + half * 0.23))
	k.paint(GOLD, -1, 0.3)
	k.column(Vector3(c.x, 0.0, c.z), 0.15, 6.6, 9.5, 6)

## Gold lamp posts along the pier and the boulevard.
func _lamps(k) -> void:
	var spots: Array[Vector3] = []
	var z := PIER_END + 6.0
	while z < -205.0:
		spots.append(Vector3(-7.6, DECK, z))
		spots.append(Vector3(7.6, DECK, z))
		z += 18.0
	z = -195.0
	while z < -148.0:
		spots.append(Vector3(-13.5, DECK, z))
		spots.append(Vector3(13.5, DECK, z))
		z += 16.0
	for i in 12:
		spots.append(ROUNDABOUT + Kit.polar(TAU * (i + 0.5) / 12.0, 33.0, DECK))
	for at in spots:
		k.paint(GOLD, -1, 0.15)
		k.column(at, 0.14, at.y, at.y + 5.5, 6)
		k.box(at + Vector3(-0.3, 0.0, -0.3), at + Vector3(0.3, 0.5, 0.3))
		k.paint(Color(1.0, 0.92, 0.7), -1, 1.0)
		k.box(at + Vector3(-0.35, 5.5, -0.35), at + Vector3(0.35, 6.3, 0.35))

## Palms: boulevard and roundabout rows, a fringe along the beach and groves on the lawns.
func _palms(world) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	var spots: Array[Vector3] = []
	var z := -196.0
	while z < -150.0:
		spots.append(Vector3(-15.5, 0.0, z))
		spots.append(Vector3(15.5, 0.0, z))
		z += 12.0
	for i in 10:
		spots.append(ROUNDABOUT + Kit.polar(TAU * i / 10.0, 38.0, 0.0))
	var tries := 0
	while spots.size() < 150 and tries < 4000:
		tries += 1
		var a := rng.randf() * TAU
		var beach := spots.size() < 90
		var r: float = _shore(a) + rng.randf_range(3.0, 16.0) if beach else rng.randf_range(60.0, _shore(a) - 10.0)
		var p := Kit.polar(a, r, 0.0)
		if _keep_clear(p):
			continue
		var crowded := false
		for other in spots:
			if Vector2(other.x - p.x, other.z - p.z).length() < 9.0:
				crowded = true
				break
		if not crowded:
			spots.append(p)
	# a few on the neck's lawn either side of the road to Sunshine City
	var neck := 0
	tries = 0
	while not link.is_empty() and neck < 16 and tries < 2000:
		tries += 1
		var p := Vector3(rng.randf_range(250.0, 318.0), 0.0, rng.randf_range(22.0, 84.0))
		if _near_road(p, 13.0) or _link_ground(p) < DECK + 0.3:
			continue
		var crowded := false
		for other in spots:
			if Vector2(other.x - p.x, other.z - p.z).length() < 11.0:
				crowded = true
				break
		if not crowded:
			spots.append(p)
			neck += 1
	_plant(world, spots, rng)

## Palms from the Jungle and City maps (worlds/geometry/CasinoPalms.glb, made by
## tools/roam_merge/casino_palms.py), drawn with the world's own foliage textures.
func _plant(world, spots: Array[Vector3], rng: RandomNumberGenerator) -> void:
	var models: Node = load("res://worlds/geometry/CasinoPalms.glb").instantiate()
	var kinds: Array[Mesh] = []
	for node in models.find_children("*", "MeshInstance3D", true, false):
		kinds.append(node.mesh)
	models.free()
	var fronds := _frond_material(world)
	var planted: Array = []
	planted.resize(kinds.size())
	for p in spots:
		var kind := rng.randi() % kinds.size()
		var basis_ := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.85, 1.15))
		if planted[kind] == null:
			planted[kind] = []
		planted[kind].append(Transform3D(basis_, Vector3(p.x, _ground(p) - 0.3, p.z)))
	var trunks := PackedVector3Array()
	for kind in kinds.size():
		if planted[kind] == null:
			continue
		var mesh: Mesh = kinds[kind].duplicate()
		for i in mesh.get_surface_count():
			# the trunk is opaque and solid; cars drive through the fronds
			var trunk := not str(kinds[kind].surface_get_material(i).resource_name).ends_with("alpha")
			mesh.surface_set_material(i, world._material("WorldTransparent_Texture~none~solid", false) if trunk else fronds)
			if trunk:
				var arrays := mesh.surface_get_arrays(i)
				var corners: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				for pose: Transform3D in planted[kind]:
					for index: int in arrays[Mesh.ARRAY_INDEX]:
						trunks.append(pose * corners[index])
		var many := MultiMesh.new()
		many.transform_format = MultiMesh.TRANSFORM_3D
		many.mesh = mesh
		many.instance_count = planted[kind].size()
		for i in many.instance_count:
			many.set_instance_transform(i, planted[kind][i])
		var view := MultiMeshInstance3D.new()
		view.multimesh = many
		view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(view)
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(trunks)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	var body := StaticBody3D.new()
	body.set_collision_layer_value(18, true)
	body.add_child(collider)
	add_child(body)

## The fronds cut out instead of blended: one draw holds many trees, which blending would sort
## wrongly. Kept among the world's materials so night falls on it with everything else.
func _frond_material(world) -> ShaderMaterial:
	var key := "WorldTransparent_Texture~none~casino"
	if not world._materials.has(key):
		var leaf := ShaderMaterial.new()
		leaf.shader = world.SURFACE
		leaf.set_shader_parameter("diffuse", load("res://worlds/textures/WorldTransparent_Texture.png"))
		leaf.set_shader_parameter("cutout", true)
		leaf.set_shader_parameter("night", float(world.night))
		world._materials[key] = leaf
	return world._materials[key]

## Roads, buildings, the pool deck and the pier stay free of trees.
func _keep_clear(p: Vector3) -> bool:
	if not link.is_empty() and _near_road(p, 12.0):
		return true
	if absf(p.x) < 20.0 and p.z < -140.0:
		return true
	if p.x > -HALL_X - 4.0 and p.x < HALL_X + 18.0 and p.z > -155.0 and p.z < TOWER_Z + 40.0:
		return true
	if p.x > -152.0 and p.x < -64.0 and p.z > -40.0 and p.z < 62.0:
		return true
	if absf(p.x) < 50.0 and p.z < -200.0:
		return true
	# race track, its grandstand and the drive to it
	if p.x > 60.0 and p.x < 200.0 and p.z > -125.0 and p.z < 75.0:
		return true
	return false

## True within `margin` of the Sunshine road's centre line or on its lay-by.
func _near_road(p: Vector3, margin: float) -> bool:
	var pad := _pad()
	var d := p - pad
	if absf(d.dot(_pad_along())) < 24.0 and d.dot(_pad_side()) > -20.0 and d.dot(_pad_side()) < 16.0:
		return true
	var points: Array = link.road
	var q := Vector2(p.x, p.z)
	for i in points.size() - 1:
		var a := Vector2(float(points[i][0]), float(points[i][2]))
		var b := Vector2(float(points[i + 1][0]), float(points[i + 1][2]))
		var t := clampf((q - a).dot(b - a) / maxf((b - a).length_squared(), 0.001), 0.0, 1.0)
		if q.distance_to(a + (b - a) * t) < margin:
			return true
	return false

# ------------------------------------------------------------------ casino
func _building(k) -> void:
	var x0 := -HALL_X
	var x1 := HALL_X
	var z0 := HALL_Z0
	var z1 := HALL_Z1
	var t := 1.2
	var ramp_x := x1 + 14.0
	# carpet
	k.paint(CARPET)
	k.box(Vector3(x0 + t, DECK, z0 + t), Vector3(x1 - t, DECK + 0.12, z1 - t))
	# gold aisle from the entrance down the middle to the slot machine
	k.paint(GOLD, -1, 0.35)
	k.box(Vector3(-0.6, DECK, z0 + t), Vector3(0.6, DECK + 0.13, SLOTS.z - 12.0))
	# walls (outside plaster, inside dark velvet via inner skins)
	k.paint(WALL_OUT)
	k.box(Vector3(x0, DECK, z0), Vector3(-12, ROOF, z0 + t))
	k.box(Vector3(12, DECK, z0), Vector3(x1, ROOF, z0 + t))
	k.box(Vector3(-12, DECK + 9.0, z0), Vector3(12, ROOF, z0 + t))
	k.box(Vector3(x0, DECK, z1 - t), Vector3(x1, ROOF, z1))
	k.box(Vector3(x0, DECK, z0), Vector3(x0 + t, ROOF, z1))
	k.box(Vector3(x1 - t, DECK, z0), Vector3(x1, ROOF, z1))
	k.paint(WALL_IN)
	var e := 0.02
	k.quad(Vector3(x0 + t + e, DECK, z0 + t), Vector3(x0 + t + e, DECK, z1 - t), Vector3(x0 + t + e, ROOF, z1 - t), Vector3(x0 + t + e, ROOF, z0 + t), Vector3.RIGHT)
	k.quad(Vector3(x1 - t - e, DECK, z0 + t), Vector3(x1 - t - e, DECK, z1 - t), Vector3(x1 - t - e, ROOF, z1 - t), Vector3(x1 - t - e, ROOF, z0 + t), Vector3.LEFT)
	k.quad(Vector3(x0 + t, DECK, z1 - t - e), Vector3(x1 - t, DECK, z1 - t - e), Vector3(x1 - t, ROOF, z1 - t - e), Vector3(x0 + t, ROOF, z1 - t - e), Vector3.FORWARD)
	var zf := z0 + t + e
	for span in [[x0 + t, -12.0, DECK], [12.0, x1 - t, DECK], [-12.0, 12.0, DECK + 9.0]]:
		k.quad(Vector3(span[1], span[2], zf), Vector3(span[0], span[2], zf), Vector3(span[0], ROOF, zf), Vector3(span[1], ROOF, zf), Vector3.BACK)
	# roof slab, landing for the ramp, parapets
	k.paint(MARBLE)
	k.box(Vector3(x0, ROOF, z0), Vector3(x1, ROOF + 1.0, z1), true)
	k.box(Vector3(x1, ROOF, 20.0), Vector3(ramp_x, ROOF + 1.0, 32.0), true)
	k.paint(CEILING)
	k.quad(Vector3(x0 + t, ROOF - e, z0 + t), Vector3(x1 - t, ROOF - e, z0 + t), Vector3(x1 - t, ROOF - e, z1 - t), Vector3(x0 + t, ROOF - e, z1 - t), Vector3.DOWN)
	k.paint(WALL_OUT)
	var top := ROOF + 1.0
	k.box(Vector3(x0, top, z0), Vector3(x1, top + 1.2, z0 + 0.8))
	k.box(Vector3(x0, top, z0), Vector3(x0 + 0.8, top + 1.2, z1))
	k.box(Vector3(x0, top, z1 - 0.8), Vector3(x1, top + 1.2, z1))
	k.box(Vector3(x1 - 0.8, top, z0), Vector3(x1, top + 1.2, 20.0))
	k.box(Vector3(x1 - 0.8, top, 32.0), Vector3(x1, top + 1.2, z1))
	k.box(Vector3(x1, top, 31.2), Vector3(ramp_x, top + 1.2, 32.0))
	k.box(Vector3(ramp_x - 0.8, top, 20.0), Vector3(ramp_x, top + 1.2, 32.0))
	for z in [24.0, 30.0]:
		k.box(Vector3(ramp_x - 2.5, DECK, z - 0.8), Vector3(ramp_x - 1.0, ROOF, z + 0.8))
	# ramp up the east side to the roof (13 m over 60 m)
	k.paint(Color.WHITE, Kit.ASPHALT, 0.0, 14.0, Vector2(x1, 0))
	k.prism([Vector3(x1, DECK + 0.08, -40.0), Vector3(ramp_x, DECK + 0.08, -40.0), Vector3(ramp_x, top, 20.0), Vector3(x1, top, 20.0)], DECK)
	k.paint(WALL_OUT)
	k.prism([Vector3(ramp_x, DECK + 1.2, -40.0), Vector3(ramp_x + 1.0, DECK + 1.2, -40.0), Vector3(ramp_x + 1.0, top + 1.2, 20.0), Vector3(ramp_x, top + 1.2, 20.0)], DECK)
	k.box(Vector3(ramp_x, DECK, 20.0), Vector3(ramp_x + 1.0, top + 1.2, 32.0))
	# facade: entrance canopy, gold frame and neon
	k.paint(GOLD, -1, 0.25)
	k.box(Vector3(-13, DECK, z0 - 0.4), Vector3(-12, DECK + 9.0, z0 + t))
	k.box(Vector3(12, DECK, z0 - 0.4), Vector3(13, DECK + 9.0, z0 + t))
	k.box(Vector3(-13, DECK + 9.0, z0 - 0.4), Vector3(13, DECK + 10.0, z0 + t))
	k.paint(Color(0.15, 0.1, 0.2))
	k.box(Vector3(-17, DECK + 10.0, z0 - 9.0), Vector3(17, DECK + 10.8, z0))
	k.paint(GOLD, -1, 0.9)
	k.quad(Vector3(-16, DECK + 9.98, z0 - 8.5), Vector3(16, DECK + 9.98, z0 - 8.5), Vector3(16, DECK + 9.98, z0 - 0.2), Vector3(-16, DECK + 9.98, z0 - 0.2), Vector3.DOWN)
	k.paint(MARBLE)
	for x in [-16.0, 16.0]:
		k.box(Vector3(x - 0.6, DECK, z0 - 8.6), Vector3(x + 0.6, DECK + 10.0, z0 - 7.4))
	k.paint(PINK, -1, 1.0)
	k.box(Vector3(x0 - 0.3, ROOF - 1.2, z0 - 0.3), Vector3(x1 + 0.3, ROOF - 0.7, z0))
	k.box(Vector3(x0 - 0.3, DECK + 0.5, z0 - 0.3), Vector3(x0 + 0.2, ROOF - 0.7, z0))
	k.box(Vector3(x1 - 0.2, DECK + 0.5, z0 - 0.3), Vector3(x1 + 0.3, ROOF - 0.7, z0))
	k.paint(CYAN, -1, 1.0)
	k.box(Vector3(x0 - 0.3, ROOF - 0.5, z0 - 0.3), Vector3(x1 + 0.3, ROOF - 0.2, z0))
	k.box(Vector3(x1, ROOF - 0.5, z0), Vector3(x1 + 0.3, ROOF - 0.2, z1))
	k.box(Vector3(x0 - 0.3, ROOF - 0.5, z0), Vector3(x0, ROOF - 0.2, z1))
	# sign board on the roof
	k.paint(Color(0.08, 0.05, 0.12))
	k.box(Vector3(-27, top, z0 - 0.2), Vector3(27, top + 11.0, z0 + 0.8))
	k.paint(PINK, -1, 1.0)
	k.box(Vector3(-27.5, top, z0 - 0.5), Vector3(27.5, top + 0.5, z0 - 0.2))
	k.box(Vector3(-27.5, top + 10.5, z0 - 0.5), Vector3(27.5, top + 11.0, z0 - 0.2))
	k.box(Vector3(-27.5, top, z0 - 0.5), Vector3(-27.0, top + 11.0, z0 - 0.2))
	k.box(Vector3(27.0, top, z0 - 0.5), Vector3(27.5, top + 11.0, z0 - 0.2))
	# display deck on top of the board for the No Power car
	k.paint(Color(0.12, 0.1, 0.16))
	k.box(Vector3(-11, SIGN_TOP, -41.0), Vector3(11, SIGN_TOP + 0.5, -24.0), true)
	k.paint(GOLD, -1, 0.9)
	k.box(Vector3(-11.2, SIGN_TOP + 0.05, -41.2), Vector3(11.2, SIGN_TOP + 0.35, -41.0))
	k.box(Vector3(-11.2, SIGN_TOP + 0.05, -24.0), Vector3(11.2, SIGN_TOP + 0.35, -23.8))
	k.paint(Color(0.3, 0.3, 0.32))
	for x in [-8.0, 8.0]:
		for z in [-33.0, -25.0]:
			k.box(Vector3(x - 0.4, top, z - 0.4), Vector3(x + 0.4, SIGN_TOP, z + 0.4))
	for x in [-20.0, 0.0, 20.0]:
		k.box(Vector3(x - 0.4, top, z0 + 0.8), Vector3(x + 0.4, top + 10.0, z0 + 4.0))
	# interior: ceiling lights, pillars, giant slot cabinets along both side walls
	k.paint(Color(1.0, 0.86, 0.6), -1, 0.8)
	var light_z := z0 + 12.0
	while light_z < z1 - 6.0:
		k.box(Vector3(x0 + 8.0, ROOF - 0.35, light_z - 0.5), Vector3(x1 - 8.0, ROOF - 0.05, light_z + 0.5))
		light_z += 12.0
	# pillars in the lobby and between the rows of tables, clear of the bays and the aisles
	for p in [Vector2(-24, -30), Vector2(24, -30), Vector2(-60, 40), Vector2(60, 40)]:
		k.paint(Color(0.16, 0.08, 0.2))
		k.box(Vector3(p.x - 1.2, DECK, p.y - 1.2), Vector3(p.x + 1.2, ROOF, p.y + 1.2))
		k.paint(GOLD, -1, 0.5)
		k.box(Vector3(p.x - 1.35, DECK + 0.12, p.y - 1.35), Vector3(p.x + 1.35, DECK + 0.6, p.y + 1.35))
		k.box(Vector3(p.x - 1.35, ROOF - 1.0, p.y - 1.35), Vector3(p.x + 1.35, ROOF - 0.5, p.y + 1.35))
	var reels := [Color(1, 0.3, 0.3), Color(1, 0.85, 0.3), Color(0.4, 1, 0.5), Color(0.4, 0.7, 1), Color(1, 0.4, 0.9)]
	var index := 0
	for side in [-1.0, 1.0]:
		var wall_x: float = x0 + t if side < 0 else x1 - t
		var face: float = wall_x - side * 3.2
		for z in [-30.0, -19.0, 52.0, 99.0]:
			k.paint(Color(0.28, 0.12, 0.36))
			k.box(Vector3(minf(wall_x, face), DECK, z - 3.2), Vector3(maxf(wall_x, face), DECK + 8.5, z + 3.2))
			k.paint(GOLD, -1, 0.4)
			k.box(Vector3(minf(wall_x, face), DECK + 8.5, z - 3.4), Vector3(maxf(wall_x, face), DECK + 9.1, z + 3.4))
			k.paint(Color(0.95, 0.95, 0.9), -1, 0.6)
			k.quad(Vector3(face - side * 0.02, DECK + 4.0, z - 2.4), Vector3(face - side * 0.02, DECK + 4.0, z + 2.4),
				Vector3(face - side * 0.02, DECK + 6.4, z + 2.4), Vector3(face - side * 0.02, DECK + 6.4, z - 2.4), Vector3(-side, 0, 0))
			for r in 3:
				k.paint(reels[(index + r * 2) % reels.size()], -1, 1.0)
				var zc: float = z - 1.6 + r * 1.6
				k.quad(Vector3(face - side * 0.05, DECK + 4.4, zc - 0.6), Vector3(face - side * 0.05, DECK + 4.4, zc + 0.6),
					Vector3(face - side * 0.05, DECK + 6.0, zc + 0.6), Vector3(face - side * 0.05, DECK + 6.0, zc - 0.6), Vector3(-side, 0, 0))
			k.paint(reels[index % reels.size()], -1, 1.0)
			k.box(Vector3(minf(wall_x, face) + 0.8, DECK + 9.1, z - 0.5), Vector3(maxf(wall_x, face) - 0.8, DECK + 10.0, z + 0.5))
			index += 1

func _signs() -> void:
	var font := preload("res://frontend/fonts/Bebas.ttf")
	for line in [["NO POWER", 7.7, 340, Color(1.0, 0.82, 0.35)], ["CASINO", 4.0, 130, Color(1.0, 0.45, 0.85)],
			["NO BROTHER", 1.75, 80, Color(0.6, 0.95, 1.0)]]:
		var label := Label3D.new()
		label.text = line[0]
		label.font = font
		label.font_size = int(line[2])
		label.pixel_size = 0.025
		label.modulate = line[3]
		label.outline_size = 0
		label.double_sided = false
		label.shaded = false
		add_child(label)
		label.position = Vector3(0.0, ROOF + 1.0 + float(line[1]), -40.25)
		label.rotation.y = PI
	# "Diederik approved" stamp hanging off the board's bottom-right corner (as seen from the front)
	var stamp := Sprite3D.new()
	stamp.texture = preload("res://roam/casino/diederik_approved.png")
	stamp.pixel_size = 4.6 / stamp.texture.get_height()
	stamp.shaded = false
	stamp.double_sided = false
	stamp.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	add_child(stamp)
	stamp.position = Vector3(-24.0, ROOF + 3.9, -40.9)
	stamp.rotation.y = PI
	stamp.rotation.z = deg_to_rad(-6.0)
	var door := Label3D.new()
	door.text = "ROULETTE   BLACKJACK   HOLD'EM   SLOTS   BIG SIX"
	door.font = font
	door.font_size = 60
	door.pixel_size = 0.02
	door.modulate = Color(1.0, 0.9, 0.6)
	door.shaded = false
	add_child(door)
	door.position = Vector3(0.0, DECK + 10.4, -49.05)
	door.rotation.y = PI
