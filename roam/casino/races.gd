extends "res://roam/casino/table_game.gd"
## No Power Downs: a stadium oval on the lawn east of the casino where four house cars race two
## laps. Each race has fresh odds; back a car and it pays its odds if it wins.
## Local space: the oval's long axis runs along Z, the start line is on the west straight
## (x = -lane, z = 0) in front of the grandstand, and the cars run north first.

const HALF := 40.0
const INNER := 20.0
const OUTER := 32.0
const LANES := [21.5, 24.5, 27.5, 30.5]
const LAPS := 2
const RACE_TIME := 24.0
const RUNNERS := [["#1 SCARLET", Color(0.85, 0.08, 0.08)], ["#2 COBALT", Color(0.12, 0.3, 0.9)],
	["#3 CANARY", Color(0.95, 0.8, 0.1)], ["#4 EMERALD", Color(0.08, 0.65, 0.25)]]
## Where the player's car parks: south of the grandstand, beside the west straight.
const BAY := Vector3(-40.0, 0.0, -34.0)

var cars: Array[Node3D] = []
var odds: Array[float] = []
var chance: Array[float] = []
var pick := 0
var racing := false
var clock := 0.0
var finish: Array[float] = []
## Per car: wobble amplitudes that make the lead change during the race.
var wobble: Array = []
var winner := 0
var order: Array[int] = []
var pick_buttons: Array[Button] = []
var board: Label
var history: Array[int] = []
var totes: Array[Label3D] = []

# ------------------------------------------------------------------ track shape
static func _lengths(r: float) -> Array:
	return [2.0 * HALF, PI * r, 2.0 * HALF, PI * r]

static func lap_length(r: float) -> float:
	return 4.0 * HALF + TAU * r

## A point on the lane of radius `r`: segment 0 west straight (northward), 1 north bend,
## 2 east straight (southward), 3 south bend; `u` runs 0..1 along the segment.
static func segment_point(seg: int, u: float, r: float) -> Vector3:
	match seg:
		0: return Vector3(-r, 0.0, -HALF + 2.0 * HALF * u)
		1:
			var a := PI - PI * u
			return Vector3(r * cos(a), 0.0, HALF + r * sin(a))
		2: return Vector3(r, 0.0, HALF - 2.0 * HALF * u)
		_:
			var b := -PI * u
			return Vector3(r * cos(b), 0.0, -HALF + r * sin(b))

## The point `s` metres along the lane from the start line.
static func lane_point(s: float, r: float) -> Vector3:
	var lengths := _lengths(r)
	s = fposmod(s + HALF, lap_length(r))
	for seg in 4:
		if s < lengths[seg]:
			return segment_point(seg, s / lengths[seg], r)
		s -= lengths[seg]
	return segment_point(0, 0.0, r)

# ------------------------------------------------------------------ model
func build(material: Material) -> void:
	var k := Kit.new()
	var steps: Array[int] = [40, 28, 40, 28]
	var y := 0.08
	for seg in 4:
		for i in steps[seg]:
			var u0 := float(i) / steps[seg]
			var u1 := float(i + 1) / steps[seg]
			var a := segment_point(seg, u0, INNER)
			var b := segment_point(seg, u0, OUTER)
			var c := segment_point(seg, u1, OUTER)
			var d := segment_point(seg, u1, INNER)
			k.paint(Color.WHITE, Kit.ASPHALT, 0.0, 14.0)
			k.quad(a + Vector3.UP * y, b + Vector3.UP * y, c + Vector3.UP * y, d + Vector3.UP * y, Vector3.UP)
			# red and white kerbs on both edges
			var stripe := Color(0.9, 0.1, 0.1) if (i + seg) % 2 == 0 else Color(0.95, 0.95, 0.95)
			k.paint(stripe)
			for edge in [[INNER - 0.8, INNER], [OUTER, OUTER + 0.8]]:
				var p := segment_point(seg, u0, edge[0])
				var q := segment_point(seg, u0, edge[1])
				var m := segment_point(seg, u1, edge[1])
				var n := segment_point(seg, u1, edge[0])
				k.quad(p + Vector3.UP * 0.12, q + Vector3.UP * 0.12, m + Vector3.UP * 0.12, n + Vector3.UP * 0.12, Vector3.UP)
	# chequered start line across the west straight
	for row in 2:
		for col in 12:
			k.paint(Color.WHITE if (row + col) % 2 == 0 else Color(0.05, 0.05, 0.05))
			var x0 := -OUTER + col
			var z0 := -1.0 + row
			k.box(Vector3(x0, y, z0), Vector3(x0 + 1.0, y + 0.03, z0 + 1.0))
	# grandstand west of the straight: stepped seating under a canopy
	var gx := -OUTER - 6.0
	k.paint(Color(0.92, 0.9, 0.85), Kit.CONCRETE, 0.0, 4.0)
	for i in 7:
		k.box(Vector3(gx - 2.0 * (i + 1), 0.0, -24.0), Vector3(gx - 2.0 * i, 1.0 + i * 1.1, 24.0))
	k.paint(Color(0.85, 0.12, 0.35))
	for i in 7:
		var top := 1.0 + i * 1.1
		k.box(Vector3(gx - 2.0 * i - 1.5, top, -23.5), Vector3(gx - 2.0 * i - 0.5, top + 0.45, 23.5))
	k.paint(WALL_COLOUR)
	k.box(Vector3(gx - 15.0, 0.0, -25.0), Vector3(gx - 14.0, 16.0, 25.0))
	for z in [-24.5, 0.0, 24.5]:
		k.box(Vector3(gx - 0.6, 0.0, z - 0.4), Vector3(gx - 0.2, 14.0, z + 0.4))
	k.paint(Color(0.10, 0.06, 0.14))
	k.box(Vector3(gx - 15.0, 14.0, -26.0), Vector3(gx + 1.0, 14.6, 26.0))
	k.paint(Color(1.0, 0.25, 0.72), -1, 1.0)
	k.box(Vector3(gx + 1.0, 13.9, -26.0), Vector3(gx + 1.2, 14.7, 26.0))
	# sign board on the canopy and a tote board at the infield
	k.paint(Color(0.08, 0.05, 0.12))
	k.box(Vector3(gx - 3.0, 14.6, -18.0), Vector3(gx - 2.4, 20.0, 18.0))
	k.paint(Color(0.08, 0.05, 0.12))
	k.box(Vector3(-2.0, 0.0, -14.0), Vector3(-1.0, 9.0, 14.0))
	k.paint(GOLD, -1, 0.5)
	k.box(Vector3(-2.2, 9.0, -14.2), Vector3(-0.8, 9.4, 14.2))
	# paddock beside the bay
	k.paint(Color.WHITE, Kit.PLAIN_ASPHALT, 0.0, 1.0)
	k.box(Vector3(BAY.x - 6.0, -0.4, BAY.z - 8.0), Vector3(-OUTER - 0.8, 0.06, BAY.z + 8.0))
	var mesh := k.commit()
	add_mesh(mesh, material, self)
	add_collision(mesh, self)
	var name_sign := text3d("NO POWER DOWNS", 240, 0.02, Color(1.0, 0.85, 0.35))
	add_child(name_sign)
	name_sign.position = Vector3(gx - 2.35, 17.3, 0.0)
	name_sign.rotation.y = PI * 0.5
	var back_sign := text3d("NO POWER DOWNS", 240, 0.02, Color(1.0, 0.85, 0.35))
	add_child(back_sign)
	back_sign.position = Vector3(gx - 3.05, 17.3, 0.0)
	back_sign.rotation.y = -PI * 0.5
	# tote board text on both faces
	for side in [-1.0, 1.0]:
		var tote := text3d("PLACE YOUR BETS", 160, 0.02, Color(1.0, 0.45, 0.85))
		add_child(tote)
		tote.position = Vector3(-1.5 + side * 0.55, 5.0, 0.0)
		tote.rotation.y = side * PI * 0.5
		totes.append(tote)
	for i in RUNNERS.size():
		var car := _car(material, RUNNERS[i][1], i + 1)
		cars.append(car)
	_grid()
	_new_odds()

const WALL_COLOUR := Color(0.96, 0.93, 0.86)

## A simple sports car, 4.4 m long, nose toward -Z.
func _car(material: Material, colour: Color, number: int) -> Node3D:
	var node := Node3D.new()
	add_child(node)
	var k := Kit.new()
	k.paint(colour)
	k.box(Vector3(-0.95, 0.35, -2.2), Vector3(0.95, 1.0, 2.2))
	k.prism([Vector3(-0.75, 1.55, -0.6), Vector3(0.75, 1.55, -0.6), Vector3(0.75, 1.55, 1.1), Vector3(-0.75, 1.55, 1.1)], 1.0)
	k.paint(Color(0.1, 0.15, 0.2), -1, 0.1)
	k.quad(Vector3(-0.75, 1.0, -1.2), Vector3(0.75, 1.0, -1.2), Vector3(0.75, 1.55, -0.6), Vector3(-0.75, 1.55, -0.6), Vector3(0, 0.6, -1))
	k.paint(Color(0.97, 0.97, 0.95))
	k.box(Vector3(-0.3, 1.0, -2.2), Vector3(0.3, 1.01, 2.2))
	k.paint(Color(0.05, 0.05, 0.05))
	for x in [-1.0, 0.75]:
		for z in [-1.45, 1.35]:
			k.box(Vector3(x, 0.0, z - 0.35), Vector3(x + 0.25, 0.7, z + 0.35))
	k.paint(Color(1.0, 0.95, 0.7), -1, 1.0)
	k.box(Vector3(-0.85, 0.65, -2.22), Vector3(-0.45, 0.85, -2.2))
	k.box(Vector3(0.45, 0.65, -2.22), Vector3(0.85, 0.85, -2.2))
	add_mesh(k.commit(), material, node)
	var tag := text3d(str(number), 120, 0.01, Color.BLACK)
	node.add_child(tag)
	tag.position = Vector3(0.0, 1.57, 0.25)
	tag.basis = Basis(Vector3.RIGHT, -PI * 0.5)
	return node

func _place(i: int, s: float) -> void:
	var r: float = LANES[i]
	var p := lane_point(s, r)
	var ahead := lane_point(s + 0.8, r)
	cars[i].position = p + Vector3.UP * 0.1
	cars[i].basis = Basis.looking_at(ahead - p, Vector3.UP)

## Cars line up across the start line.
func _grid() -> void:
	for i in cars.size():
		_place(i, -4.0)

# ------------------------------------------------------------------ racing
func _tote(text: String) -> void:
	for t in totes:
		t.text = text

func _new_odds() -> void:
	chance.clear()
	odds.clear()
	var sum := 0.0
	for i in RUNNERS.size():
		var strength := pow(randf_range(0.6, 2.0), 1.6)
		chance.append(strength)
		sum += strength
	for i in chance.size():
		chance[i] /= sum
		# pays back about 88% on average, never less than 1.2x
		odds.append(maxf(1.2, snappedf(0.88 / chance[i], 0.1)))

## Progress (laps run) of car `i` at time `t`: a short launch, a wobble that swaps places,
## then a coast-down after the line.
func _laps(i: int, t: float) -> float:
	var total: float = finish[i]
	if t >= total:
		var after := t - total
		return LAPS + 0.06 * (1.0 - exp(-after / 1.5))
	var u := t / total
	var u0 := 0.12
	var c := 1.0 / (1.0 - u0 * 0.5)
	var w := c * u * u / (2.0 * u0) if u < u0 else c * (u - u0 * 0.5)
	var g := w
	var amps: Array = wobble[i]
	for j in amps.size():
		g += float(amps[j]) * sin(PI * (j + 1) * w) / (PI * (j + 1))
	return LAPS * g

func _start() -> void:
	if racing or not take(stake_amount()):
		return
	# pick the winner from the odds, then the rest of the order at random
	var roll := randf()
	winner = chance.size() - 1
	for i in chance.size():
		roll -= chance[i]
		if roll <= 0.0:
			winner = i
			break
	order = [winner]
	var rest: Array[int] = []
	for i in RUNNERS.size():
		if i != winner:
			rest.append(i)
	rest.shuffle()
	order.append_array(rest)
	finish.resize(RUNNERS.size())
	var t := RACE_TIME
	for i in order:
		finish[i] = t
		t += randf_range(0.2, 1.1)
	wobble.clear()
	for i in RUNNERS.size():
		wobble.append([randf_range(-0.3, 0.3), randf_range(-0.22, 0.22), randf_range(-0.15, 0.15)])
	clock = 0.0
	racing = true
	busy = true
	_tote("AND THEY'RE OFF")
	say("And they're off!", PAPER)
	refresh()
	GameAudio.sfx("Select_SFX")

func _process(delta: float) -> void:
	if not racing:
		return
	clock += delta
	var standings: Array = []
	for i in cars.size():
		var laps := _laps(i, clock)
		# from the grid 4 m behind the line to the line itself after the last lap
		_place(i, laps * lap_length(LANES[i]) - 4.0 * (1.0 - laps / LAPS))
		standings.append([laps, i])
	standings.sort_custom(func(a, b): return a[0] > b[0])
	if board:
		var lines := []
		for place in standings.size():
			var i: int = standings[place][1]
			var lap := mini(LAPS, int(standings[place][0]) + 1)
			lines.append("%d.  %s   lap %d" % [place + 1, RUNNERS[i][0], lap])
		board.text = "\n".join(lines)
	if clock > finish.max() + 2.5:
		_settle()

func _settle() -> void:
	racing = false
	busy = false
	var amount := stake_amount()
	var paid := 0
	if pick == winner:
		paid = int(round(amount * odds[pick]))
	settle(amount, paid)
	history.push_front(winner)
	history.resize(mini(history.size(), 8))
	var name_text: String = RUNNERS[winner][0]
	_tote(name_text + " WINS")
	if paid > 0:
		say("%s wins at %.1fx!  You collect %s." % [name_text, odds[winner], money(paid)], WIN)
	else:
		say("%s wins. Better luck next race." % name_text, PAPER)
	if board:
		var lines := []
		for place in order.size():
			lines.append("%d.  %s" % [place + 1, RUNNERS[order[place]][0]])
		board.text = "\n".join(lines)
	_grid()
	_new_odds()
	refresh()
	if main_button:
		main_button.grab_focus()

# ------------------------------------------------------------------ screen
func title() -> String:
	return "NO POWER DOWNS"

## High above the east side, looking across the whole oval at the grandstand.
func view() -> Array:
	return [Vector3(84.0, 44.0, -14.0), Vector3(-8.0, 0.0, -14.0)]

func greeting() -> String:
	return "Four cars, two laps. Back a car; it pays its odds if it wins."

func _build_controls(column: VBoxContainer) -> void:
	column.add_child(caption("BACK A CAR"))
	var group := ButtonGroup.new()
	for i in RUNNERS.size():
		var b := button("", _choose.bind(i), true)
		b.button_group = group
		b.custom_minimum_size = Vector2(230, 24)
		b.button_pressed = i == pick
		column.add_child(b)
		pick_buttons.append(b)

func _build_actions(row: HBoxContainer) -> void:
	main_button = big_button("RACE", _start)
	row.add_child(main_button)

## Standings in a box at the top left, clear of the betting panel.
func _build_footer(_column: VBoxContainer) -> void:
	var box := PanelContainer.new()
	box.position = Vector2(16, 16)
	var back := style(Color(INK, 0.85))
	back.set_content_margin_all(10)
	box.add_theme_stylebox_override("panel", back)
	ui.add_child(box)
	var column := VBoxContainer.new()
	box.add_child(column)
	column.add_child(caption("STANDINGS"))
	board = label("", 17, PAPER, Fonts.BODY)
	column.add_child(board)
	var past := []
	for i in history:
		past.append(str(RUNNERS[i][0]).get_slice(" ", 0))
	if not past.is_empty():
		board.text = "Last winners: " + "  ".join(past)

func _closed_screen() -> void:
	pick_buttons.clear()
	board = null

func _choose(i: int) -> void:
	pick = i
	GameAudio.sfx("Select_SFX")
	refresh()

func _refresh_game() -> void:
	for i in pick_buttons.size():
		pick_buttons[i].text = "%s   pays %.1fx" % [RUNNERS[i][0], odds[i]]
