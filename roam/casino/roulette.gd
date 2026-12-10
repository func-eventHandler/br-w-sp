extends "res://roam/casino/table_game.gd"
## Car-scale single-zero roulette wheel and its betting screen (see table_game.gd).

const ORDER := [0,32,15,19,4,21,2,25,17,34,6,27,13,36,11,30,8,23,10,5,24,16,33,1,20,14,31,9,22,18,29,7,28,12,35,3,26]
const REDS := [1,3,5,7,9,12,14,16,18,19,21,23,25,27,30,32,34,36]
## [label, kind, payout multiple]
const BETS := [["Red","red",1],["Black","black",1],["Odd","odd",1],["Even","even",1],
	["1 - 18","low",1],["19 - 36","high",1],["1st 12","d1",2],["2nd 12","d2",2],["3rd 12","d3",2],
	["Number","single",35]]
const POCKET_RED := Color(0.72, 0.07, 0.07)
const POCKET_BLACK := Color(0.07, 0.07, 0.08)
const POCKET_GREEN := Color(0.05, 0.48, 0.2)
const RIM := 9.6
const TRACK := 8.05
const REST := 6.25
const SPIN_TIME := 8.0
const DROP_TIME := 5.6

var wheel: Node3D
var ball: MeshInstance3D
var bet := 0
var number := 17
var history: Array = []
var spinning := false
## True once a spin has finished, so the ball rides its pocket while the wheel idles.
var resting := false
var clock := 0.0
var wheel_start := 0.0
var wheel_speed := 2.2
var result := 0
var ball_turns := 4.0
var bet_buttons: Array[Button] = []
var number_label: Label
var summary_label: Label
var history_row: HBoxContainer

# ------------------------------------------------------------------ model
func build(material: Material) -> void:
	var k := Kit.new()
	k.paint(Color(0.32, 0.16, 0.07))
	k.wall(RIM, 0.0, 1.2, 72)
	k.paint(GOLD, -1, 0.35)
	k.ring(8.4, 1.2, RIM, 1.2, 72)
	k.paint(Color(0.45, 0.25, 0.1))
	k.ring(8.4, 1.2, 7.9, 0.7, 72)
	add_mesh(k.commit(), material, self)
	var body := StaticBody3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = RIM
	shape.height = 2.4
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	add_child(body)

	wheel = Node3D.new()
	add_child(wheel)
	var w := Kit.new()
	var step := TAU / ORDER.size()
	for i in ORDER.size():
		var a0 := (i - 0.5) * step
		var a1 := (i + 0.5) * step
		var colour := _colour(ORDER[i])
		w.paint(colour.lightened(0.08))
		w.ring(7.0, 0.72, 7.9, 0.72, 2, a0, a1)
		w.paint(colour.darkened(0.25))
		w.ring(5.4, 0.62, 7.0, 0.62, 2, a0, a1)
		w.paint(GOLD, -1, 0.3)
		w.quad(Kit.polar(a0 - 0.006, 5.4, 0.62), Kit.polar(a0 - 0.006, 7.9, 0.74), Kit.polar(a0 + 0.006, 7.9, 0.74), Kit.polar(a0 + 0.006, 5.4, 0.62))
	w.paint(Color(0.62, 0.36, 0.14))
	w.ring(4.2, 0.9, 5.4, 0.62, 37)
	w.paint(GOLD, -1, 0.15)
	w.ring(1.1, 2.0, 4.2, 0.9, 37)
	w.ring(0.0, 2.0, 1.1, 2.0, 12)
	w.wall(0.35, 2.0, 3.3, 10)
	for angle in [0.0, PI * 0.5]:
		var dir := Kit.polar(angle, 1.0, 0.0)
		var side := Kit.polar(angle + PI * 0.5, 0.18, 0.0)
		var p := dir * 1.6
		w.box(Vector3(minf(-p.x, p.x) - absf(side.x), 3.0, minf(-p.z, p.z) - absf(side.z)), Vector3(maxf(-p.x, p.x) + absf(side.x), 3.3, maxf(-p.z, p.z) + absf(side.z)))
	add_mesh(w.commit(), material, wheel)
	var font := Fonts.DISPLAY
	for i in ORDER.size():
		var label := Label3D.new()
		label.text = str(ORDER[i])
		label.font = font
		label.font_size = 64
		label.pixel_size = 0.0115
		label.shaded = false
		label.double_sided = true
		label.modulate = Color(1, 0.97, 0.9)
		label.outline_size = 0
		wheel.add_child(label)
		var angle := i * step
		label.position = Kit.polar(angle, 7.45, 0.76)
		# Lie flat with the top of each number toward the rim.
		label.basis = Basis(Vector3.UP, angle - PI * 0.5) * Basis(Vector3.RIGHT, -PI * 0.5)
	ball = MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.36
	sphere.height = 0.72
	ball.mesh = sphere
	var shine := StandardMaterial3D.new()
	shine.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shine.albedo_color = Color(0.97, 0.97, 0.95)
	ball.material_override = shine
	add_child(ball)
	_place_ball(0.4, REST, 0.98)

static func _colour(n: int) -> Color:
	if n == 0:
		return POCKET_GREEN
	return POCKET_RED if n in REDS else POCKET_BLACK

func _place_ball(angle: float, radius: float, height: float) -> void:
	ball.position = Kit.polar(angle, radius, height)

static func wins(kind: String, n: int, pick: int) -> bool:
	if n == 0:
		return kind == "single" and pick == 0
	match kind:
		"red": return n in REDS
		"black": return not n in REDS
		"odd": return n % 2 == 1
		"even": return n % 2 == 0
		"low": return n <= 18
		"high": return n >= 19
		"d1": return n <= 12
		"d2": return n >= 13 and n <= 24
		"d3": return n >= 25
		"single": return n == pick
	return false

# ------------------------------------------------------------------ spin
func _wheel_angle(t: float) -> float:
	var s := minf(t, SPIN_TIME)
	return wheel_start + wheel_speed * (s - s * s / (2.0 * SPIN_TIME))

func _process(delta: float) -> void:
	if not spinning:
		wheel.rotation.y += delta * 0.15
		# the ball stays in the winning pocket and turns with the wheel until the next spin
		if resting:
			_place_ball(wheel.rotation.y + ORDER.find(result) * TAU / ORDER.size(), REST, 0.98)
		return
	clock += delta
	wheel.rotation.y = _wheel_angle(clock)
	var pocket: float = ORDER.find(result) * TAU / ORDER.size()
	var landing := _wheel_angle(DROP_TIME) + pocket
	if clock < DROP_TIME:
		var u := clock / DROP_TIME
		var travel := 1.0 - (1.0 - u) * (1.0 - u)
		var angle := landing + TAU * ball_turns * (1.0 - travel)
		var drop := clampf((clock - (DROP_TIME - 1.1)) / 1.1, 0.0, 1.0)
		var radius := lerpf(TRACK, REST, drop * drop)
		var hop := absf(sin(drop * PI * 3.0)) * 0.7 * (1.0 - drop)
		_place_ball(angle, radius, lerpf(1.08, 0.98, drop) + hop)
	else:
		_place_ball(_wheel_angle(clock) + pocket, REST, 0.98)
	if clock >= SPIN_TIME:
		_settle()

func _spin() -> void:
	if spinning or not take(stake_amount()):
		return
	result = ORDER[randi() % ORDER.size()]
	wheel_start = wheel.rotation.y
	wheel_speed = randf_range(1.9, 2.6)
	ball_turns = float(randi_range(4, 6))
	clock = 0.0
	spinning = true
	busy = true
	say("No more bets...", PAPER)
	refresh()
	GameAudio.sfx("Select_SFX")

func _settle() -> void:
	spinning = false
	busy = false
	resting = true
	var entry: Array = BETS[bet]
	var amount := stake_amount()
	var paid := 0
	if wins(entry[1], result, number):
		paid = amount * (int(entry[2]) + 1)
	settle(amount, paid)
	history.push_front(result)
	history.resize(mini(history.size(), 10))
	var outcome := "%d %s" % [result, "Green" if result == 0 else ("Red" if result in REDS else "Black")]
	if paid > 0:
		say("%s  -  You win %s!" % [outcome, money(paid - amount)], WIN)
	else:
		say("%s  -  The house wins." % outcome, PAPER)
	refresh()
	if main_button:
		main_button.grab_focus()

# ------------------------------------------------------------------ screen
func title() -> String:
	return "ROULETTE"

## Above the parked car, looking down at the wheel, which sits left of the betting panel.
## Six bays round the wheel; the dealer's car takes the gap toward the hall's side wall.
func seat_spots() -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	for i in 6:
		out.append(bay(deg_to_rad(-4.0 + 48.0 * i), 14.0))
	return out

func default_seat() -> int:
	return 3

func dealer_spot() -> Transform3D:
	return bay(deg_to_rad(-64.0), RIM + 2.8)

func has_dealer() -> bool:
	return true

func view() -> Array:
	return [Vector3(-8.0, 10.0, -16.0), Vector3(-3.6, 0.0, 0.5)]

func greeting() -> String:
	return "Pick a bet and a stake, then spin."

func _build_controls(column: VBoxContainer) -> void:
	column.add_child(caption("BET"))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	column.add_child(grid)
	var group := ButtonGroup.new()
	for i in BETS.size():
		var b := button(BETS[i][0], _choose.bind(i), true)
		b.button_group = group
		b.custom_minimum_size = Vector2(74, 24)
		b.button_pressed = i == bet
		grid.add_child(b)
		bet_buttons.append(b)
	var row: Array = stepper("NUMBER", func(): _number(-1), func(): _number(1))
	column.add_child(row[0])
	number_label = row[1]
	summary_label = label("", 13, PAPER, Fonts.BODY)
	summary_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(summary_label)

func _build_actions(row: HBoxContainer) -> void:
	main_button = big_button("SPIN", _spin)
	row.add_child(main_button)

func _build_footer(column: VBoxContainer) -> void:
	column.add_child(caption("LAST NUMBERS"))
	history_row = HBoxContainer.new()
	history_row.add_theme_constant_override("separation", 3)
	column.add_child(history_row)

func _closed_screen() -> void:
	bet_buttons.clear()

func _choose(i: int) -> void:
	bet = i
	GameAudio.sfx("Select_SFX")
	refresh()

func _number(step: int) -> void:
	number = posmod(number + step, 37)
	bet = BETS.size() - 1
	bet_buttons[bet].button_pressed = true
	refresh()

func _refresh_game() -> void:
	number_label.text = str(number)
	var entry: Array = BETS[bet]
	var target: String = str(number) if entry[1] == "single" else str(entry[0])
	summary_label.text = "%s on %s pays %d to 1." % [money(stake_amount()), target, int(entry[2])]
	for child in history_row.get_children():
		child.queue_free()
	for n in history:
		var chip := Label.new()
		chip.text = str(n)
		chip.custom_minimum_size = Vector2(21, 21)
		chip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		chip.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		chip.add_theme_font_override("font", Fonts.DISPLAY)
		chip.add_theme_font_size_override("font_size", 14)
		chip.add_theme_stylebox_override("normal", style(_colour(n).lightened(0.1)))
		history_row.add_child(chip)
