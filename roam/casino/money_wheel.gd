extends "res://roam/casino/table_game.gd"
## Big Six money wheel: a 10 m upright wheel of 54 slots with a clapper on top.
## Bet on a symbol; it pays its number to 1 when the clapper stops on it.
## Local space: the wheel turns about the X axis and faces -X, where the car parks.

## [label, pays to 1, slots, colour]
const SYMBOLS := [["$1", 1, 24, Color(0.92, 0.88, 0.80)], ["$2", 2, 15, Color(0.30, 0.55, 0.95)],
	["$5", 5, 7, Color(0.35, 0.80, 0.40)], ["$10", 10, 4, Color(0.95, 0.55, 0.15)],
	["$20", 20, 2, Color(0.80, 0.25, 0.85)], ["JOKER", 45, 1, Color(0.95, 0.15, 0.20)],
	["NO POWER", 45, 1, Color(0.98, 0.80, 0.25)]]
const RADIUS := 4.8
const HUB := Vector3(0.0, 6.0, 0.0)
const SPIN_TIME := 7.5

var wheel: Node3D
var clapper: Node3D
## Slot index -> symbol index, laid out so the big payers are spread around the wheel.
var slots: Array[int] = []
var pick := 0
var spinning := false
var clock := 0.0
var start_angle := 0.0
var end_angle := 0.0
var landed := 0
var pick_buttons: Array[Button] = []
var history: Array[int] = []
var history_row: HBoxContainer

func _layout() -> void:
	# Spread each symbol evenly: place them in order of rarity at their ideal spacing.
	var n := 0
	for s in SYMBOLS:
		n += int(s[2])
	slots.resize(n)
	slots.fill(-1)
	for si in range(SYMBOLS.size() - 1, -1, -1):
		var count: int = SYMBOLS[si][2]
		for j in count:
			var at := int(round(float(j) * n / count + si * 3.3)) % n
			while slots[at] != -1:
				at = (at + 1) % n
			slots[at] = si

func build(material: Material) -> void:
	_layout()
	var n := slots.size()
	var step := TAU / n
	var k := Kit.new()
	# A-frame stand and a base plinth
	k.paint(Color(0.22, 0.10, 0.28))
	k.box(Vector3(-1.6, 0.0, -4.2), Vector3(1.6, 0.8, 4.2))
	k.paint(GOLD, -1, 0.3)
	for side in [-1.0, 1.0]:
		k.tube(Vector3(0.9, 0.8, side * 3.6), Vector3(0.9, HUB.y, side * 0.3), 0.25, 0.2, 6)
	k.box(Vector3(0.6, HUB.y - 0.3, -0.3), Vector3(1.2, HUB.y + 0.3, 0.3))
	var mesh := k.commit()
	add_mesh(mesh, material, self)
	add_collision(mesh, self)

	wheel = Node3D.new()
	wheel.position = HUB
	add_child(wheel)
	var w := Kit.new()
	for i in n:
		var a0 := (i - 0.5) * step
		var a1 := (i + 0.5) * step
		var colour: Color = SYMBOLS[slots[i]][3]
		w.paint(colour)
		w.quad(_rim(a0, 1.6), _rim(a0, RADIUS - 0.35), _rim(a1, RADIUS - 0.35), _rim(a1, 1.6), Vector3.LEFT)
		w.paint(GOLD, -1, 0.4)
		w.quad(_rim(a0, RADIUS - 0.35), _rim(a0, RADIUS), _rim(a1, RADIUS), _rim(a1, RADIUS - 0.35), Vector3.LEFT)
		w.paint(Color(0.15, 0.1, 0.05))
		w.quad(_rim(a0 - 0.004, 1.6, -0.01), _rim(a0 - 0.004, RADIUS - 0.35, -0.01), _rim(a0 + 0.004, RADIUS - 0.35, -0.01), _rim(a0 + 0.004, 1.6, -0.01), Vector3.LEFT)
		# rim pegs the clapper ticks over
		w.paint(Color(0.9, 0.9, 0.92))
		var peg := _rim(a0, RADIUS - 0.15, -0.25)
		w.box(peg - Vector3(0.12, 0.08, 0.08), peg + Vector3(0.12, 0.08, 0.08))
	# gold hub, the rim's outer band and the back face
	for i in 36:
		var a0 := TAU * i / 36.0
		var a1 := TAU * (i + 1) / 36.0
		w.paint(GOLD, -1, 0.3)
		w.tri(_rim(0.0, 0.0), _rim(a0, 1.6), _rim(a1, 1.6), Vector3.LEFT)
		w.paint(Color(0.12, 0.06, 0.16))
		w.quad(_rim(a0, RADIUS), _rim(a1, RADIUS), _rim(a1, RADIUS, 0.6), _rim(a0, RADIUS, 0.6), _rim((a0 + a1) * 0.5, 1.0))
		w.quad(_rim(a0, 0.0, 0.6), _rim(a0, RADIUS, 0.6), _rim(a1, RADIUS, 0.6), _rim(a1, 0.0, 0.6), Vector3.RIGHT)
	add_mesh(w.commit(), material, wheel)
	for i in n:
		var symbol: Array = SYMBOLS[slots[i]]
		var text: String = symbol[0]
		var size := 72 if text.length() <= 3 else 54
		var l := text3d(text, size, 0.0045, Color(0.08, 0.06, 0.1) if slots[i] == 0 else Color.WHITE)
		wheel.add_child(l)
		var angle := i * step
		l.position = _rim(angle, RADIUS - 1.55, -0.02)
		# facing -X, reading outward along the spoke
		l.basis = Basis(Vector3.RIGHT, angle) * Basis(Vector3.UP, -PI * 0.5) * Basis(Vector3.BACK, PI * 0.5)
	var logo := text3d("NO POWER", 64, 0.012, Color(0.08, 0.06, 0.1))
	wheel.add_child(logo)
	logo.position = Vector3(-0.02, 0.0, 0.0)
	logo.basis = Basis(Vector3.UP, -PI * 0.5)

	clapper = Node3D.new()
	clapper.position = HUB + Vector3(-0.5, RADIUS + 0.9, 0.0)
	add_child(clapper)
	var c := Kit.new()
	c.paint(Color(0.95, 0.15, 0.2), -1, 0.4)
	c.prism([Vector3(-0.15, 0.0, -0.5), Vector3(0.15, 0.0, -0.5), Vector3(0.15, 0.0, 0.5), Vector3(-0.15, 0.0, 0.5)], -0.01)
	c.tri(Vector3(-0.15, 0.0, -0.5), Vector3(-0.15, 0.0, 0.5), Vector3(-0.15, -1.4, 0.0), Vector3.LEFT)
	c.tri(Vector3(0.15, 0.0, -0.5), Vector3(0.15, 0.0, 0.5), Vector3(0.15, -1.4, 0.0), Vector3.RIGHT)
	add_mesh(c.commit(), material, clapper)
	wheel.rotation.x = -_slot_angle(randi() % n)

## A point on the wheel face at `angle` (0 = top, increasing toward +Z) and `radius`.
func _rim(angle: float, radius: float, x := 0.0) -> Vector3:
	return Vector3(x, cos(angle) * radius, sin(angle) * radius)

func _slot_angle(i: int) -> float:
	return i * TAU / slots.size()

func _slot_at_top() -> int:
	var n := slots.size()
	return posmod(int(round(-wheel.rotation.x / (TAU / n))), n)

func _process(delta: float) -> void:
	if not spinning:
		return
	clock += delta
	var u := clampf(clock / SPIN_TIME, 0.0, 1.0)
	var eased := 1.0 - pow(1.0 - u, 3.0)
	var before := _slot_at_top()
	wheel.rotation.x = lerpf(start_angle, end_angle, eased)
	if _slot_at_top() != before:
		clapper.rotation.x = 0.35
		GameAudio.sfx("Rollover_SFX", -14)
	clapper.rotation.x = move_toward(clapper.rotation.x, 0.0, delta * 3.0)
	if u >= 1.0:
		_stop()

func _spin() -> void:
	if spinning or not take(stake_amount()):
		return
	landed = randi() % slots.size()
	start_angle = wheel.rotation.x
	# Turn forward (top slot moves toward -Z) several times and land on the slot's centre.
	var target := -_slot_angle(landed)
	var turns := randi_range(3, 5)
	end_angle = start_angle - fposmod(start_angle - target, TAU) - TAU * turns
	clock = 0.0
	spinning = true
	busy = true
	say("Round and round...", PAPER)
	refresh()
	GameAudio.sfx("Select_SFX")

func _stop() -> void:
	spinning = false
	busy = false
	clapper.rotation.x = 0.0
	var si: int = slots[landed]
	var symbol: Array = SYMBOLS[si]
	var amount := stake_amount()
	var paid := 0
	if si == pick:
		paid = amount * (int(symbol[1]) + 1)
	settle(amount, paid)
	history.push_front(si)
	history.resize(mini(history.size(), 10))
	if paid > 0:
		say("%s!  You win %s." % [symbol[0], money(paid - amount)], WIN)
	else:
		say("%s.  The house wins." % symbol[0], PAPER)
	refresh()
	if main_button:
		main_button.grab_focus()

# ------------------------------------------------------------------ screen
func title() -> String:
	return "BIG SIX"

## Behind and above the parked car, looking at the wheel face.
## Six bays in an arc in front of the wheel (-X); the dealer's car stands beside it.
func seat_spots() -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	for i in 6:
		out.append(bay(deg_to_rad(120.0 + 24.0 * i), 19.5))
	return out

func default_seat() -> int:
	return 2

func dealer_spot() -> Transform3D:
	return Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-2.5, 0.0, 9.5))

func has_dealer() -> bool:
	return true

func view() -> Array:
	return [Vector3(-20.0, 7.5, -6.0), Vector3(0.0, 5.8, 2.6)]

func greeting() -> String:
	return "Pick a symbol. It pays its number to 1; the Joker and No Power pay 45 to 1."

func _build_controls(column: VBoxContainer) -> void:
	column.add_child(caption("BET ON"))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	column.add_child(grid)
	var group := ButtonGroup.new()
	for i in SYMBOLS.size():
		var b := button("%s  %d:1" % [SYMBOLS[i][0], SYMBOLS[i][1]], _choose.bind(i), true)
		b.button_group = group
		b.custom_minimum_size = Vector2(74, 24)
		b.add_theme_font_size_override("font_size", 14)
		b.button_pressed = i == pick
		grid.add_child(b)
		pick_buttons.append(b)

func _build_actions(row: HBoxContainer) -> void:
	main_button = big_button("SPIN", _spin)
	row.add_child(main_button)

func _build_footer(column: VBoxContainer) -> void:
	column.add_child(caption("LAST SPINS"))
	history_row = HBoxContainer.new()
	history_row.add_theme_constant_override("separation", 3)
	column.add_child(history_row)

func _closed_screen() -> void:
	pick_buttons.clear()

func _choose(i: int) -> void:
	pick = i
	GameAudio.sfx("Select_SFX")
	refresh()

func _refresh_game() -> void:
	for child in history_row.get_children():
		child.queue_free()
	for si in history:
		var chip := Label.new()
		var text: String = SYMBOLS[si][0]
		chip.text = "J" if text == "JOKER" else ("NP" if text == "NO POWER" else text.trim_prefix("$"))
		chip.custom_minimum_size = Vector2(21, 21)
		chip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		chip.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		chip.add_theme_font_override("font", Fonts.DISPLAY)
		chip.add_theme_font_size_override("font_size", 14)
		chip.add_theme_color_override("font_color", INK)
		chip.add_theme_stylebox_override("normal", style(SYMBOLS[si][3]))
		history_row.add_child(chip)
