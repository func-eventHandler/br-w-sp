extends "res://roam/casino/table_game.gd"
## Giant three-reel slot machine against the casino's back wall, with a pull lever.
## Each reel stops on a symbol drawn by weight; three of a kind on the centre line pays the
## multiple in the table, cherries pay on their own. The Diederik stamp is the jackpot.
## Local space: the machine faces -Z, where the car parks.

## [name, weight, multiple for three in a row, colour]. Return to player is about 94%.
const SYMBOLS := [["DIEDERIK", 1, 500, Color.WHITE], ["7", 2, 50, Color(0.85, 0.05, 0.08)],
	["BAR", 3, 25, Color(0.08, 0.08, 0.1)], ["$", 4, 15, Color(0.05, 0.55, 0.15)],
	["BELL", 5, 10, Color(0.85, 0.6, 0.05)], ["CHERRY", 6, 8, Color(0.8, 0.0, 0.25)],
	["LEMON", 7, 5, Color(0.8, 0.75, 0.0)]]
const CHERRY := 5
const ONE_CHERRY := 1
const TWO_CHERRIES := 2
const FACES := 8
const DRUM := 3.0
const AXIS_Y := 6.0
const REEL_X := [-3.4, 0.0, 3.4]
const STOP_TIMES := [1.8, 2.5, 3.2]
const CABINET := Color(0.30, 0.08, 0.40)
## Cabinet roof height (local); the header sits on top and must stay under the casino ceiling.
const TOP := 9.6

var reels: Array[Node3D] = []
## faces[reel][face] = [label, sprite]
var faces: Array = []
var stopped: Array[bool] = [true, true, true]
var spin_from: Array[float] = [0.0, 0.0, 0.0]
var spin_to: Array[float] = [0.0, 0.0, 0.0]
var result: Array[int] = [0, 0, 0]
var spinning := false
var clock := 0.0
var lever: Node3D
var bulbs: Array[Label3D] = []
var celebrate := 0.0
var stamp_texture: Texture2D = preload("res://roam/casino/diederik_approved.png")

func build(material: Material) -> void:
	var k := Kit.new()
	var front := -3.4
	var back := 3.4
	var top := TOP
	# cabinet shell around the reels: side walls, roof, lower body and the front panel with windows
	k.paint(CABINET)
	k.box(Vector3(-6.2, 0.0, front), Vector3(-5.2, top, back))
	k.box(Vector3(5.2, 0.0, front), Vector3(6.2, top, back))
	k.box(Vector3(-6.2, top - 1.0, front), Vector3(6.2, top, back))
	k.box(Vector3(-6.2, 0.0, front), Vector3(6.2, 2.6, back))
	k.box(Vector3(-5.2, 0.0, back - 0.6), Vector3(5.2, top, back))
	var win_lo := AXIS_Y - 1.4
	var win_hi := AXIS_Y + 1.4
	var panel_z := front - 0.3
	var xs := [-5.2]
	for x: float in REEL_X:
		xs.append(x - 1.45)
		xs.append(x + 1.45)
	xs.append(5.2)
	k.paint(Color(0.18, 0.05, 0.25))
	for i in range(0, xs.size(), 2):
		k.box(Vector3(xs[i], win_lo, panel_z), Vector3(xs[i + 1], win_hi, front))
	k.box(Vector3(-5.2, 2.6, panel_z), Vector3(5.2, win_lo, front))
	k.box(Vector3(-5.2, win_hi, panel_z), Vector3(5.2, top - 1.0, front))
	# gold window frames and the pay line
	k.paint(GOLD, -1, 0.45)
	for x: float in REEL_X:
		k.box(Vector3(x - 1.6, win_lo - 0.15, panel_z - 0.08), Vector3(x + 1.6, win_lo, panel_z))
		k.box(Vector3(x - 1.6, win_hi, panel_z - 0.08), Vector3(x + 1.6, win_hi + 0.15, panel_z))
		k.box(Vector3(x - 1.6, win_lo, panel_z - 0.08), Vector3(x - 1.45, win_hi, panel_z))
		k.box(Vector3(x + 1.45, win_lo, panel_z - 0.08), Vector3(x + 1.6, win_hi, panel_z))
	k.paint(Color(1.0, 0.2, 0.3), -1, 1.0)
	k.box(Vector3(-5.0, AXIS_Y - 0.04, panel_z - 0.1), Vector3(-4.85, AXIS_Y + 0.04, panel_z - 0.08))
	k.box(Vector3(4.85, AXIS_Y - 0.04, panel_z - 0.1), Vector3(5.0, AXIS_Y + 0.04, panel_z - 0.08))
	# coin tray and the lit header
	k.paint(GOLD, -1, 0.3)
	k.box(Vector3(-3.5, 2.6, front - 1.6), Vector3(3.5, 3.0, front))
	k.paint(Color(0.10, 0.03, 0.14))
	k.box(Vector3(-6.4, top, front - 0.4), Vector3(6.4, top + 2.4, back - 1.0))
	k.paint(Color(1.0, 0.25, 0.72), -1, 1.0)
	k.box(Vector3(-6.5, top, front - 0.5), Vector3(6.5, top + 0.2, front - 0.4))
	k.box(Vector3(-6.5, top + 2.2, front - 0.5), Vector3(6.5, top + 2.4, front - 0.4))
	# lever housing on the right side (seen from the car, +X is on the left)
	k.paint(GOLD, -1, 0.3)
	k.box(Vector3(-6.9, AXIS_Y - 1.0, -0.6), Vector3(-6.2, AXIS_Y + 1.0, 0.6))
	var mesh := k.commit()
	add_mesh(mesh, material, self)
	add_collision(mesh, self)

	lever = Node3D.new()
	lever.position = Vector3(-6.6, AXIS_Y, 0.0)
	add_child(lever)
	var l := Kit.new()
	l.paint(Color(0.85, 0.85, 0.9))
	l.tube(Vector3.ZERO, Vector3(-0.4, 3.6, 0.0), 0.14, 0.12, 6)
	l.paint(Color(0.9, 0.05, 0.1), -1, 0.3)
	l.box(Vector3(-0.85, 3.5, -0.45), Vector3(0.05, 4.4, 0.45))
	add_mesh(l.commit(), material, lever)

	var step := TAU / FACES
	var radius := DRUM
	for r in REEL_X.size():
		var reel := Node3D.new()
		reel.position = Vector3(REEL_X[r], AXIS_Y, 0.0)
		add_child(reel)
		reels.append(reel)
		var d := Kit.new()
		for i in FACES:
			var a0 := (i - 0.5) * step
			var a1 := (i + 0.5) * step
			d.paint(Color(0.97, 0.96, 0.92) if i % 2 == 0 else Color(0.93, 0.92, 0.88))
			d.quad(_face(a0, radius, -1.4), _face(a0, radius, 1.4), _face(a1, radius, 1.4), _face(a1, radius, -1.4), _face(i * step, 1.0, 0.0))
		add_mesh(d.commit(), material, reel)
		var row: Array = []
		for i in FACES:
			var holder := Node3D.new()
			reel.add_child(holder)
			var angle := i * step
			holder.position = _face(angle, radius * cos(step * 0.5) + 0.03, 0.0)
			holder.basis = Basis(Vector3.RIGHT, angle) * Basis(Vector3.UP, PI)
			var text := text3d("", 150, 0.011, Color.BLACK)
			holder.add_child(text)
			var stamp := Sprite3D.new()
			stamp.texture = stamp_texture
			stamp.pixel_size = 2.1 / stamp_texture.get_height()
			stamp.shaded = false
			stamp.double_sided = false
			stamp.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
			holder.add_child(stamp)
			row.append([text, stamp])
		faces.append(row)
		for i in FACES:
			_set_face(r, i, _draw())
		reel.rotation.x = -randi_range(0, FACES - 1) * step

	var header := text3d("NO POWER SLOTS", 150, 0.012, Color(1.0, 0.85, 0.35))
	add_child(header)
	header.position = Vector3(0.0, TOP + 1.2, front - 0.55)
	header.rotation.y = PI
	bulbs.append(header)
	# pay table on the cabinet's front, under the windows
	var lines := []
	for s in SYMBOLS:
		lines.append("%s x3  pays %d" % [s[0], s[2]])
	lines.append("CHERRY x2  pays %d   x1  pays %d" % [TWO_CHERRIES, ONE_CHERRY])
	var table := text3d("   ".join(lines.slice(0, 3)) + "\n" + "   ".join(lines.slice(3, 6)) + "\n" + "   ".join(lines.slice(6)), 40, 0.012, Color(1.0, 0.92, 0.7))
	add_child(table)
	table.position = Vector3(0.0, 3.6, panel_z - 0.05)
	table.rotation.y = PI

## A point on a drum: angle 0 faces -Z (the window), positive angles are above it.
func _face(angle: float, radius: float, x: float) -> Vector3:
	return Vector3(x, sin(angle) * radius, -cos(angle) * radius)

func _draw() -> int:
	var total := 0
	for s in SYMBOLS:
		total += int(s[1])
	var roll := randi() % total
	for i in SYMBOLS.size():
		roll -= int(SYMBOLS[i][1])
		if roll < 0:
			return i
	return SYMBOLS.size() - 1

func _set_face(reel: int, face: int, symbol: int) -> void:
	var parts: Array = faces[reel][face]
	var text: Label3D = parts[0]
	var stamp: Sprite3D = parts[1]
	var s: Array = SYMBOLS[symbol]
	stamp.visible = symbol == 0
	text.visible = symbol != 0
	text.text = s[0]
	text.modulate = s[3]
	text.font_size = 150 if str(s[0]).length() <= 3 else 72

func _front_face(reel: int) -> int:
	return posmod(int(round(-reels[reel].rotation.x / (TAU / FACES))), FACES)

## The multiple the three symbols on the pay line return (0 when they lose).
static func payout(symbols: Array) -> int:
	if symbols[0] == symbols[1] and symbols[1] == symbols[2]:
		return int(SYMBOLS[symbols[0]][2])
	var cherries := symbols.count(CHERRY)
	if cherries == 2:
		return TWO_CHERRIES
	if cherries == 1:
		return ONE_CHERRY
	return 0

func _process(delta: float) -> void:
	if celebrate > 0.0:
		celebrate -= delta
		var on := int(celebrate * 8.0) % 2 == 0
		for b in bulbs:
			b.modulate = Color(1.0, 0.85, 0.35) if on else Color(1.0, 0.3, 0.8)
	if lever:
		lever.rotation.x = move_toward(lever.rotation.x, 0.0, delta * 1.5)
	if not spinning:
		return
	clock += delta
	var done := true
	for r in reels.size():
		var t: float = STOP_TIMES[r]
		var u := clampf(clock / t, 0.0, 1.0)
		# fast at first, easing into the stop
		var e := 1.0 - pow(1.0 - u, 3.0)
		reels[r].rotation.x = lerpf(spin_from[r], spin_to[r], e)
		if u < 1.0:
			done = false
		elif not stopped[r]:
			stopped[r] = true
			GameAudio.sfx("Select_SFX", -6)
	if done:
		_stop()

func _spin() -> void:
	if spinning or not take(stake_amount()):
		return
	var step := TAU / FACES
	for r in reels.size():
		result[r] = _draw()
		var front := _front_face(r)
		for i in FACES:
			if absi(posmod(i - front + FACES / 2, FACES) - FACES / 2) > 1:
				_set_face(r, i, _draw())
		var target := (front + FACES / 2) % FACES
		_set_face(r, target, result[r])
		spin_from[r] = reels[r].rotation.x
		var goal := -target * step
		var turns := 4 + r * 2
		spin_to[r] = spin_from[r] - fposmod(spin_from[r] - goal, TAU) - TAU * turns
		stopped[r] = false
	clock = 0.0
	spinning = true
	busy = true
	lever.rotation.x = -0.9
	say("Spinning...", PAPER)
	refresh()
	GameAudio.sfx("Select_SFX")

func _stop() -> void:
	spinning = false
	busy = false
	var amount := stake_amount()
	var multiple := payout(result)
	var paid := amount * multiple
	settle(amount, paid)
	var names := []
	for s in result:
		names.append(SYMBOLS[s][0])
	var line := " | ".join(names)
	if multiple >= 100:
		say("%s\nDIEDERIK APPROVED! JACKPOT: %s!" % [line, money(paid)], WIN)
		celebrate = 6.0
	elif multiple > 1:
		say("%s\nYou win %s!" % [line, money(paid)], WIN)
		celebrate = 2.0 if multiple >= 10 else 0.8
	elif multiple == 1:
		say("%s\nA cherry: your bet comes back." % line, PAPER)
	else:
		say("%s\nNo win." % line, PAPER)
	refresh()
	if main_button:
		main_button.grab_focus()

# ------------------------------------------------------------------ screen
func title() -> String:
	return "NO POWER SLOTS"

## From above the parked car, looking at the reels.
func view() -> Array:
	return [Vector3(-3.0, 8.0, -19.0), Vector3(-2.4, 5.6, 0.0)]

func greeting() -> String:
	return "Three of a kind on the line pays; three Diederik stamps pay 500 times the stake."

func _build_actions(row: HBoxContainer) -> void:
	main_button = big_button("PULL", _spin)
	row.add_child(main_button)
