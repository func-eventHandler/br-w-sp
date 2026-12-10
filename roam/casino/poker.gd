extends "res://roam/casino/table_game.gd"
## Car-scale Texas hold'em at a round table with six seat bays. Fixed limit: the small bet is the
## stake (pre-flop and flop), the big bet twice the stake (turn and river), blinds are half a stake
## and a stake, and a betting round allows a bet and three raises.
## The house fills empty seats with AI players parked in random vehicles from the garage; they bet
## from bottomless stacks, so only the player's money is at risk. occupants (table_game.gd) holds
## who sits where, ready for a multiplayer session to seat real players instead.
## Local space: the dealer's car parks at -X; the seats fan round the rest of the table.

signal acted(action: String)

const Cards := preload("res://roam/casino/cards.gd")
const VehicleCatalog := preload("res://vehicles/vehicle_catalog.gd")
const FELT := Color(0.05, 0.30, 0.22)
const WOOD := Color(0.30, 0.13, 0.06)
const RADIUS := 6.0
const TOP := 1.25
const SEAT_REACH := 13.5
const MAX_BETS := 4
const STREETS := ["PRE-FLOP", "FLOP", "TURN", "RIVER"]
const AI_NAMES := ["Lucky Lou", "Big Sal", "Diamond Dee", "Two-Pair Terry", "Slick Rick", "Chips McGee",
	"Ace Vegas", "Nitro Nina", "Bluffing Bob", "High Card Hal"]
## Vehicles the house players turn up in: the big ones are half the fun.
const AI_VEHICLES := ["BigTruck", "MonsterTruck", "Tank", "Taxi", "Police", "BR5_Schoolbus", "BR5_Camper",
	"BR5_Scud", "BR5_PanzerTruck", "BR5_Taurus", "BR5_Mule", "BR5_Bison", "Hound", "Rally7", "BR5_Horse"]

var material: Material
var deck: Array = []
## Per seat: {"name", "hole": [cards], "in": still in the hand, "round": put in this round,
## "total": put in this hand, "nodes": card nodes, "label": Label3D, "car": Node3D}
var players: Dictionary = {}
var order: Array[int] = []
var board: Array = []
var pot := 0
var to_match := 0
var bets_this_round := 0
var button_seat := -1
var in_hand := false
var waiting := false
var card_nodes: Array[Node3D] = []
var pot_label: Label3D
var deal_button: Button
var fold_button: Button
var call_button: Button
var raise_button: Button
var rng := RandomNumberGenerator.new()
## The stake when the hand was dealt (the stepper is locked until it ends).
var hand_stake := 0

# ------------------------------------------------------------------ model
func build(mat: Material) -> void:
	material = mat
	rng.randomize()
	var k := Kit.new()
	k.paint(WOOD)
	k.wall(RADIUS + 0.6, 0.0, TOP + 0.15, 48)
	k.ring(RADIUS, TOP + 0.15, RADIUS + 0.6, TOP + 0.15, 48)
	k.paint(FELT)
	k.ring(0.0, TOP, RADIUS, TOP, 48)
	k.paint(GOLD, -1, 0.5)
	k.ring(RADIUS - 0.5, TOP + 0.01, RADIUS - 0.3, TOP + 0.01, 48)
	# chip racks in front of the dealer
	for i in 4:
		k.paint([Color(0.85, 0.12, 0.12), Color(0.1, 0.3, 0.9), Color(0.1, 0.6, 0.2), Color(0.1, 0.1, 0.1)][i])
		k.box(Vector3(-RADIUS + 0.4, TOP, -1.8 + i * 0.95), Vector3(-RADIUS + 1.2, TOP + 0.35, -1.0 + i * 0.95))
	var mesh := k.commit()
	add_mesh(mesh, material, self)
	add_collision(mesh, self)
	var print_line := text3d("NO POWER HOLD'EM", 72, 0.014, Color(GOLD, 0.9))
	add_child(print_line)
	print_line.position = Vector3(-2.6, TOP + 0.02, 0.0)
	print_line.basis = Basis(Vector3.UP, PI * 0.5) * Basis(Vector3.RIGHT, -PI * 0.5)
	pot_label = text3d("", 90, 0.022, WIN)
	add_child(pot_label)
	pot_label.position = Vector3(0.0, TOP + 2.6, 0.0)
	pot_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED

# ------------------------------------------------------------------ seats
func seat_spots() -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	for i in 6:
		out.append(bay(PI + deg_to_rad(60.0 + 48.0 * i), SEAT_REACH))
	return out

func default_seat() -> int:
	return 3

func dealer_spot() -> Transform3D:
	return bay(PI, RADIUS + 2.6)

func has_dealer() -> bool:
	return true

func seat_angle(i: int) -> float:
	return PI + deg_to_rad(60.0 + 48.0 * i)

func seat_dir(i: int) -> Vector3:
	var a := seat_angle(i)
	return Vector3(cos(a), 0.0, -sin(a))

## Fills the other seats with house players parked in their vehicles.
func _seated() -> void:
	for i in occupants.size():
		if occupants[i] == "" and rng.randf() < 0.8:
			occupants[i] = "ai"
	if occupants.count("ai") == 0:
		occupants[(seat + 3) % occupants.size()] = "ai"
	var names := AI_NAMES.duplicate()
	names.shuffle()
	var spots := seat_spots()
	for i in occupants.size():
		if occupants[i] == "":
			continue
		var entry := {"name": "YOU" if occupants[i] == "player" else names.pop_back(), "hole": [],
			"in": false, "round": 0, "total": 0, "nodes": []}
		var tag := text3d(entry.name, 64, 0.02, PAPER)
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		add_child(tag)
		tag.position = seat_dir(i) * (RADIUS + 1.2) + Vector3.UP * (TOP + 2.2)
		entry.label = tag
		if occupants[i] == "ai":
			entry.car = park_vehicle(self, AI_VEHICLES[rng.randi_range(0, AI_VEHICLES.size() - 1)], 0, spots[i], true)
		players[i] = entry

## Parks a vehicle's model (no driving) with its nose at the bay's front edge. Used for the dealer
## cars too (casino.gd).
static func park_vehicle(parent: Node3D, id: String, skin: int, spot: Transform3D, nose_to_spot := false) -> Node3D:
	var holder := Node3D.new()
	parent.add_child(holder)
	var visual = preload("res://vehicles/vehicle_visual.gd").new()
	holder.add_child(visual)
	var spec: Dictionary = VehicleCatalog.resolve(id)
	visual.assemble(spec, skin if skin > 0 else int(spec.get("skin", 1)))
	var box := AABB(Vector3(-1.0, 0.0, -2.0), Vector3(2.0, 1.5, 4.0))
	if visual.proxy:
		box = visual.proxy.transform * visual.proxy.get_aabb()
		visual.proxy.hide()
	var pose := spot
	if nose_to_spot:
		# bay markers sit about a car's half length from the front edge; long vehicles reach back
		pose.origin += spot.basis * Vector3(0.0, 0.0, -2.4 - box.position.z)
	pose.origin.y -= minf(box.position.y, 0.0)
	holder.transform = pose
	var body := StaticBody3D.new()
	body.set_collision_layer_value(18, true)
	var shape := BoxShape3D.new()
	shape.size = box.size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position = box.get_center()
	body.add_child(collider)
	holder.add_child(body)
	return holder

func _closed_screen() -> void:
	_clear_table()
	for i in players:
		var entry: Dictionary = players[i]
		if entry.has("car") and is_instance_valid(entry.car):
			entry.car.queue_free()
		entry.label.queue_free()
	players.clear()
	for i in occupants.size():
		if occupants[i] == "ai":
			occupants[i] = ""
	deal_button = null
	fold_button = null
	call_button = null
	raise_button = null

# ------------------------------------------------------------------ cards
func _deal_card() -> Array:
	return deck.pop_back()

func _clear_table() -> void:
	for c in card_nodes:
		if is_instance_valid(c):
			c.queue_free()
	card_nodes.clear()
	board.clear()
	pot = 0
	pot_label.text = ""

## Slides a card from the dealer to `spot`, turned to be read from `facing` (seat angle).
func _deal_to(spot: Vector3, card: Array, face_up: bool, facing: float) -> Node3D:
	var node := Cards.make(self, card, face_up, material)
	node.position = Vector3(-RADIUS + 1.0, TOP + 1.0, 0.0)
	node.basis = Basis(Vector3.UP, facing)
	card_nodes.append(node)
	GameAudio.sfx("Rollover_SFX")
	var tween := create_tween()
	tween.tween_property(node, "position", spot, 0.25).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	await tween.finished
	return node

func _hole_spot(i: int, n: int) -> Vector3:
	var d := seat_dir(i)
	var side := Vector3(d.z, 0.0, -d.x)
	if occupants[i] == "player":
		# nearer the middle and off to the camera's side, clear of the player's own vehicle
		return d * (RADIUS - 2.9) + side * (n * 1.9 - 3.0) + Vector3.UP * (TOP + 0.02 + n * 0.05)
	return d * (RADIUS - 1.7) + side * (n - 0.5) * 1.9 + Vector3.UP * (TOP + 0.02 + n * 0.05)

func _board_spot(n: int) -> Vector3:
	var d := seat_dir(seat)
	var side := Vector3(d.z, 0.0, -d.x)
	return d * 0.6 + side * (n - 2) * 1.9 + Vector3.UP * (TOP + 0.02)

# ------------------------------------------------------------------ hand
func _deal() -> void:
	if in_hand or busy:
		return
	hand_stake = stake_amount()
	var small := hand_stake / 2
	if hand_stake > int(Campaign.state.money):
		say("Not enough money for the blinds.", RED)
		return
	_clear_table()
	deck = Cards.shoe(1)
	order.clear()
	for i in players:
		order.append(i)
	order.sort()
	button_seat = _next_seat(button_seat if button_seat >= 0 else order[0], order)
	for i in order:
		var p: Dictionary = players[i]
		p.hole = []
		p.nodes = []
		p.in = true
		p.round = 0
		p.total = 0
		_tag(i, "")
	in_hand = true
	busy = true
	refresh()
	# blinds (heads-up: the button posts the small blind)
	var sb := button_seat if order.size() == 2 else _next_seat(button_seat, order)
	var bb := _next_seat(sb, order)
	if not _put(sb, small) or not _put(bb, hand_stake):
		in_hand = false
		busy = false
		refresh()
		return
	to_match = hand_stake
	bets_this_round = 1
	say("Dealing...", PAPER)
	for n in 2:
		for i in _from(_next_seat(button_seat, order)):
			var card := _deal_card()
			players[i].hole.append(card)
			var face_up: bool = occupants[i] == "player"
			var node: Node3D = await _deal_to(_hole_spot(i, n), card, face_up, seat_angle(i))
			players[i].nodes.append(node)
	var first := _next_seat(bb, order)
	for street in 4:
		if street > 0:
			for i in order:
				players[i].round = 0
			to_match = 0
			bets_this_round = 0
			var count: int = [0, 3, 1, 1][street]
			if street == 1:
				_deal_card()
			for n in count:
				var card := _deal_card()
				board.append(card)
				await _deal_to(_board_spot(board.size() - 1), card, true, seat_angle(seat))
			first = _next_seat(button_seat, order)
		await _betting(street, first)
		if _live().size() < 2:
			break
	await _showdown()

## One betting round from `first`. Ends when everyone still in has acted and matched the bet.
func _betting(street: int, first: int) -> void:
	var size := hand_stake * (2 if street >= 2 else 1)
	var acted_since: Dictionary = {}
	var at := first
	var guard := 0
	while guard < 60:
		guard += 1
		var live := _live()
		if live.size() < 2:
			return
		var done := true
		for i in live:
			if not acted_since.has(i) or players[i].round < to_match:
				done = false
				break
		if done:
			return
		if not players[at].in:
			at = _next_seat(at, order)
			continue
		var owe: int = to_match - players[at].round
		var action := ""
		if occupants[at] == "player":
			action = await _ask_player(owe, size)
		else:
			await wait(0.5)
			action = _ai_choice(at, owe, size, street)
		match action:
			"fold":
				players[at].in = false
				_tag(at, "FOLD")
				for node: Node3D in players[at].nodes:
					node.queue_free()
				players[at].nodes.clear()
				if occupants[at] == "player":
					settle(players[at].total, 0)
			"raise":
				if not _put(at, owe + size):
					players[at].in = false
					_tag(at, "FOLD")
				else:
					to_match = players[at].round
					bets_this_round += 1
					_tag(at, "BET" if owe == 0 else "RAISE")
					acted_since.clear()
			_:
				if owe > 0 and not _put(at, owe):
					players[at].in = false
					_tag(at, "FOLD")
				else:
					_tag(at, "CALL" if owe > 0 else "CHECK")
		acted_since[at] = true
		at = _next_seat(at, order)

func _ask_player(owe: int, size: int) -> String:
	busy = false
	waiting = true
	refresh()
	call_button.text = "CALL " + money(owe) if owe > 0 else "CHECK"
	raise_button.text = ("RAISE " if owe > 0 else "BET ") + money(owe + size)
	raise_button.disabled = bets_this_round >= MAX_BETS or owe + size > int(Campaign.state.money)
	fold_button.disabled = owe == 0
	call_button.disabled = owe > int(Campaign.state.money)
	say("Your move." if owe == 0 else "%s to call." % money(owe), PAPER)
	call_button.grab_focus()
	var action: String = await acted
	waiting = false
	busy = true
	refresh()
	return action

func _act(action: String) -> void:
	if waiting:
		acted.emit(action)

## Moves `amount` from a player into the pot. The player's share comes out of their money.
func _put(i: int, amount: int) -> bool:
	if occupants[i] == "player" and not take(amount):
		return false
	players[i].round += amount
	players[i].total += amount
	pot += amount
	pot_label.text = "POT " + money(pot)
	return true

func _live() -> Array:
	return order.filter(func(i): return players[i].in)

func _from(start: int) -> Array:
	var out: Array = []
	var at := start
	for n in order.size():
		out.append(at)
		at = _next_seat(at, order)
	return out

static func _next_seat(from: int, seats: Array[int]) -> int:
	for i in seats:
		if i > from:
			return i
	return seats[0]

func _tag(i: int, action: String) -> void:
	var entry: Dictionary = players[i]
	entry.label.text = entry.name + ("\n" + action if action != "" else "")
	entry.label.modulate = Color(PAPER, 0.45) if action == "FOLD" else (WIN if occupants[i] == "player" else PAPER)

func _showdown() -> void:
	var live := _live()
	var winners: Array = []
	var text := ""
	if live.size() == 1:
		winners = live
		text = "%s takes the pot of %s." % [players[live[0]].name, money(pot)]
	else:
		for i in live:
			for node: Node3D in players[i].nodes:
				Cards.show_face(node, true)
		await wait(0.6)
		var best := -1
		for i in live:
			var score := evaluate(players[i].hole + board)
			if score > best:
				best = score
				winners = [i]
			elif score == best:
				winners.append(i)
		var names := ", ".join(winners.map(func(i): return players[i].name))
		text = "%s %s with %s: %s." % [names, "win" if winners.size() > 1 or occupants[winners[0]] == "player" else "wins",
			hand_name(best), money(pot / winners.size())]
		for i in live:
			_tag(i, hand_name(evaluate(players[i].hole + board)))
	var mine := order.filter(func(i): return occupants[i] == "player")
	if not mine.is_empty() and players[mine[0]].in:
		var share := pot / winners.size() if mine[0] in winners else 0
		settle(players[mine[0]].total, share)
	say(text, WIN if not mine.is_empty() and mine[0] in winners else PAPER)
	in_hand = false
	busy = false
	refresh()
	if deal_button:
		deal_button.grab_focus()

# ------------------------------------------------------------------ house players
## Calls, raises or folds on a Monte Carlo estimate of the hand's chance against the others still
## in, compared with the price of calling. A little randomness keeps them from being readable.
func _ai_choice(i: int, owe: int, size: int, street: int) -> String:
	var rivals := _live().size() - 1
	var equity := estimate(players[i].hole, board, rivals, 120, rng)
	var price := float(owe) / float(pot + owe) if owe > 0 else 0.0
	var mood := rng.randf_range(-0.06, 0.06)
	var can_raise := bets_this_round < MAX_BETS
	var strong := 1.0 / (rivals + 1) + 0.22 + street * 0.02
	if can_raise and (equity + mood > strong or rng.randf() < 0.05):
		return "raise"
	if owe == 0 or equity + mood >= price:
		return "call"
	return "fold"

static func estimate(hole: Array, shown: Array, rivals: int, trials: int, random: RandomNumberGenerator) -> float:
	var used := {}
	for c in hole + shown:
		used[str(c)] = true
	var rest: Array = []
	for c in Cards.shoe(1):
		if not used.has(str(c)):
			rest.append(c)
	var score := 0.0
	for t in trials:
		# partial shuffle: draw what this trial needs from the top
		var need := 5 - shown.size() + rivals * 2
		for n in need:
			var j := random.randi_range(n, rest.size() - 1)
			var swap = rest[n]
			rest[n] = rest[j]
			rest[j] = swap
		var full: Array = shown + rest.slice(0, 5 - shown.size())
		var mine := evaluate(hole + full)
		var best := true
		var ties := 0
		for r in rivals:
			var at := 5 - shown.size() + r * 2
			var theirs := evaluate(rest.slice(at, at + 2) + full)
			if theirs > mine:
				best = false
				break
			if theirs == mine:
				ties += 1
		if best:
			score += 1.0 / (ties + 1)
	return score / trials

# ------------------------------------------------------------------ hand ranking
const HAND_NAMES := ["High card", "One pair", "Two pair", "Three of a kind", "Straight", "Flush",
	"Full house", "Four of a kind", "Straight flush"]

static func rank_value(r: String) -> int:
	match r:
		"A": return 14
		"K": return 13
		"Q": return 12
		"J": return 11
	return int(r)

static func hand_name(score: int) -> String:
	return HAND_NAMES[score / 1048576]

## Best five-card hand from up to seven cards as one comparable number: the category times 16^5
## plus up to five tie-break ranks in base 16.
static func evaluate(cards: Array) -> int:
	var counts := {}
	var suits := {}
	for c in cards:
		var v := rank_value(str(c[0]))
		counts[v] = int(counts.get(v, 0)) + 1
		if not suits.has(c[1]):
			suits[c[1]] = []
		suits[c[1]].append(v)
	for s in suits:
		if suits[s].size() >= 5:
			var high := _straight_high(suits[s])
			if high > 0:
				return _score(8, [high])
	var by_count: Array = counts.keys()
	by_count.sort_custom(func(a, b): return counts[a] > counts[b] or (counts[a] == counts[b] and a > b))
	var top: int = by_count[0]
	if counts[top] == 4:
		return _score(7, [top, _highest(counts.keys(), [top], 1)[0]])
	if counts[top] == 3 and by_count.size() > 1 and counts[by_count[1]] >= 2:
		return _score(6, [top, by_count[1]])
	for s in suits:
		if suits[s].size() >= 5:
			var flush: Array = suits[s].duplicate()
			flush.sort()
			flush.reverse()
			return _score(5, flush.slice(0, 5))
	var high := _straight_high(counts.keys())
	if high > 0:
		return _score(4, [high])
	if counts[top] == 3:
		return _score(3, [top] + _highest(counts.keys(), [top], 2))
	if counts[top] == 2 and by_count.size() > 1 and counts[by_count[1]] == 2:
		var pairs := [top, by_count[1]]
		return _score(2, pairs + _highest(counts.keys(), pairs, 1))
	if counts[top] == 2:
		return _score(1, [top] + _highest(counts.keys(), [top], 3))
	return _score(0, _highest(counts.keys(), [], 5))

static func _score(category: int, ranks: Array) -> int:
	var s := category
	for n in 5:
		s = s * 16 + (int(ranks[n]) if n < ranks.size() else 0)
	return s

static func _highest(values: Array, skip: Array, n: int) -> Array:
	var left := values.filter(func(v): return not v in skip)
	left.sort()
	left.reverse()
	return left.slice(0, n)

## Highest card of a straight among these ranks (the wheel A-2-3-4-5 counts as 5), or 0.
static func _straight_high(values: Array) -> int:
	var have := {}
	for v in values:
		have[v] = true
	if have.has(14):
		have[1] = true
	for high in range(14, 4, -1):
		var ok := true
		for d in 5:
			if not have.has(high - d):
				ok = false
				break
		if ok:
			return high
	return 0

# ------------------------------------------------------------------ screen
func _init() -> void:
	# a hand can run to many bets, so the table opens at the second-lowest stake
	stake = 1

func title() -> String:
	return "HOLD'EM"

## Behind and above the default seat, looking over the table.
func view() -> Array:
	var d := seat_dir(default_seat())
	# right above the player's own vehicle, under the ceiling (12 m over the table), so even a
	# Scud's missile stays out of the way
	var side := Vector3(d.z, 0.0, -d.x)
	# off to the side that the game panel covers, so the car hides behind the panel
	return [d * 12.0 - side * 5.0 + Vector3.UP * 10.5, d * 0.5 + side * 2.5]

func greeting() -> String:
	return "Fixed-limit hold'em. The stake is the small bet; blinds are half a stake and a stake."

func _build_actions(row: HBoxContainer) -> void:
	deal_button = big_button("DEAL", _deal, 120.0)
	row.add_child(deal_button)
	main_button = deal_button

func _build_controls(column: VBoxContainer) -> void:
	column.add_child(caption("PLAY"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	column.add_child(row)
	fold_button = button("FOLD", _act.bind("fold"))
	call_button = button("CHECK", _act.bind("call"))
	raise_button = button("BET", _act.bind("raise"))
	for b in [fold_button, call_button, raise_button]:
		b.custom_minimum_size = Vector2(74, 28)
		b.clip_text = true
		row.add_child(b)

func _step_stake(step: int) -> void:
	if not in_hand:
		super._step_stake(step)

func close() -> void:
	if in_hand:
		say("Finish the hand first.", RED)
		return
	super.close()

func _refresh_game() -> void:
	var mine := waiting and not busy
	if not mine:
		fold_button.disabled = true
		call_button.disabled = true
		raise_button.disabled = true
	deal_button.disabled = in_hand or busy
	leave_button.disabled = in_hand or busy
