extends "res://roam/casino/table_game.gd"
## Car-scale blackjack: a half-moon table with giant cards dealt from a six-deck shoe.
## Dealer stands on all 17s, blackjack pays 3 to 2, double down on the first two cards.
## Local space: the dealer's car parks at -X behind the straight edge; six seat bays fan round the
## curved side (+X).

const Cards := preload("res://roam/casino/cards.gd")
const RANKS := Cards.RANKS
const SUITS := Cards.SUITS
const FELT := Color(0.04, 0.36, 0.20)
const WOOD := Color(0.35, 0.16, 0.07)
const RADIUS := 7.0
const TOP := 1.25
const SHOE := Vector3(1.4, TOP, -5.0)
const DECKS := 6

var material: Material
var shoe: Array = []
var player: Array = []
var dealer: Array = []
var bet := 0
var doubled := false
var cards: Array[Node3D] = []
var hole_card: Node3D
var deal_button: Button
var hit_button: Button
var stand_button: Button
var double_button: Button
var player_total: Label3D
var dealer_total: Label3D
var in_hand := false

func build(mat: Material) -> void:
	material = mat
	var k := Kit.new()
	# half-moon: the round side faces the player (+X), the straight edge is the dealer's (-X)
	var segs := 28
	k.paint(WOOD)
	for i in segs:
		var a0 := -PI * 0.5 + PI * i / segs
		var a1 := -PI * 0.5 + PI * (i + 1) / segs
		k.quad(Kit.polar(a0, RADIUS + 0.6, 0.0), Kit.polar(a1, RADIUS + 0.6, 0.0), Kit.polar(a1, RADIUS + 0.6, TOP + 0.15), Kit.polar(a0, RADIUS + 0.6, TOP + 0.15), Kit.polar((a0 + a1) * 0.5, 1.0, 0.0))
	k.ring(RADIUS, TOP + 0.15, RADIUS + 0.6, TOP + 0.15, segs, -PI * 0.5, PI * 0.5)
	k.box(Vector3(-1.4, 0.0, -RADIUS - 0.6), Vector3(0.0, TOP + 0.15, RADIUS + 0.6))
	k.paint(FELT)
	k.ring(0.0, TOP, RADIUS, TOP, segs, -PI * 0.5, PI * 0.5)
	k.paint(GOLD, -1, 0.5)
	k.ring(4.6, TOP + 0.01, 4.8, TOP + 0.01, segs, -PI * 0.42, PI * 0.42)
	# the shoe and the chip rack
	k.paint(Color(0.12, 0.1, 0.1))
	k.box(SHOE + Vector3(-0.8, 0.0, -0.6), SHOE + Vector3(0.8, 0.7, 0.6))
	k.paint(Color(0.85, 0.12, 0.12))
	k.box(Vector3(-1.2, TOP, 1.6), Vector3(-0.3, TOP + 0.35, 4.6))
	k.paint(Color(0.1, 0.3, 0.9))
	k.box(Vector3(-1.2, TOP, -1.2), Vector3(-0.3, TOP + 0.35, 1.4))
	var mesh := k.commit()
	add_mesh(mesh, material, self)
	add_collision(mesh, self)
	var felt_print := text3d("BLACKJACK PAYS 3 TO 2", 64, 0.012, Color(GOLD, 0.9))
	add_child(felt_print)
	felt_print.position = Vector3(3.2, TOP + 0.02, 0.0)
	felt_print.basis = Basis(Vector3.UP, PI * 0.5) * Basis(Vector3.RIGHT, -PI * 0.5)
	var rule := text3d("DEALER STANDS ON 17", 48, 0.010, Color(PAPER, 0.75))
	add_child(rule)
	rule.position = Vector3(2.4, TOP + 0.02, 0.0)
	rule.basis = felt_print.basis
	dealer_total = text3d("", 90, 0.02, Color.WHITE)
	add_child(dealer_total)
	dealer_total.position = Vector3(1.6, TOP + 1.6, 3.6)
	dealer_total.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	player_total = text3d("", 90, 0.02, WIN)
	add_child(player_total)
	player_total.position = Vector3(4.4, TOP + 1.6, 3.6)
	player_total.billboard = BaseMaterial3D.BILLBOARD_ENABLED

# ------------------------------------------------------------------ cards
func _draw_card() -> Array:
	if shoe.size() < 52:
		shoe.clear()
		for d in DECKS:
			for s in SUITS:
				for r in RANKS:
					shoe.append([r, s])
		shoe.shuffle()
	return shoe.pop_back()

static func total(hand: Array) -> int:
	var sum := 0
	var aces := 0
	for c: Array in hand:
		var r: String = c[0]
		if r == "A":
			aces += 1
			sum += 11
		elif r in ["J", "Q", "K"]:
			sum += 10
		else:
			sum += int(r)
	while sum > 21 and aces > 0:
		sum -= 10
		aces -= 1
	return sum

static func is_soft(hand: Array) -> bool:
	var hard := 0
	for c: Array in hand:
		var r: String = c[0]
		hard += 1 if r == "A" else (10 if r in ["J", "Q", "K"] else int(r))
	return hard + 10 <= 21 and hand.any(func(c): return c[0] == "A")

static func natural(hand: Array) -> bool:
	return hand.size() == 2 and total(hand) == 21

## A giant card lying on the felt, turned to be read from the player's seat.
func _card_node(card: Array, face_up: bool) -> Node3D:
	var node := Cards.make(self, card, face_up, material)
	node.basis = seat_turn()
	return node

func _show_face(node: Node3D, up: bool) -> void:
	Cards.show_face(node, up)

## Slides a card from the shoe to `spot`.
func _deal_to(spot: Vector3, card: Array, face_up := true) -> Node3D:
	var node := _card_node(card, face_up)
	node.position = SHOE + Vector3(0.0, 1.0, 0.0)
	cards.append(node)
	GameAudio.sfx("Rollover_SFX")
	var tween := create_tween()
	tween.tween_property(node, "position", spot, 0.32).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	await tween.finished
	return node

## Card spots: the player's cards fan out along the curve toward their seat, the dealer's along the
## edge.
func _player_spot(i: int) -> Vector3:
	return seat_turn() * Vector3(4.4, TOP + 0.02 + i * 0.05, -2.2 + i * 1.25)

func _dealer_spot(i: int) -> Vector3:
	return Vector3(1.6, TOP + 0.02 + i * 0.05, -2.2 + i * 1.25)

func _clear_cards() -> void:
	for c in cards:
		c.queue_free()
	cards.clear()
	hole_card = null
	player.clear()
	dealer.clear()
	player_total.text = ""
	dealer_total.text = ""

func _hand_text(hand: Array) -> String:
	var t := total(hand)
	if t > 21:
		return "BUST"
	if natural(hand):
		return "BLACKJACK"
	return ("SOFT %d" % t) if is_soft(hand) else str(t)

# ------------------------------------------------------------------ round
func _deal() -> void:
	if in_hand:
		return
	bet = stake_amount()
	if not take(bet):
		return
	_clear_cards()
	in_hand = true
	doubled = false
	busy = true
	refresh()
	say("Dealing...", PAPER)
	player.append(_draw_card())
	await _deal_to(_player_spot(0), player[0])
	dealer.append(_draw_card())
	await _deal_to(_dealer_spot(0), dealer[0])
	player.append(_draw_card())
	await _deal_to(_player_spot(1), player[1])
	dealer.append(_draw_card())
	hole_card = await _deal_to(_dealer_spot(1), dealer[1], false)
	player_total.text = _hand_text(player)
	dealer_total.text = _hand_text([dealer[0]])
	if natural(player) or natural(dealer):
		await _finish()
		return
	busy = false
	say("Hit, stand or double?", PAPER)
	refresh()
	hit_button.grab_focus()

func _hit() -> void:
	if not in_hand or busy:
		return
	busy = true
	refresh()
	player.append(_draw_card())
	await _deal_to(_player_spot(player.size() - 1), player.back())
	player_total.text = _hand_text(player)
	if total(player) >= 21:
		await _finish()
		return
	busy = false
	refresh()
	hit_button.grab_focus()

func _stand() -> void:
	if not in_hand or busy:
		return
	busy = true
	refresh()
	await _finish()

func _double() -> void:
	if not in_hand or busy or player.size() != 2:
		return
	if not take(bet):
		return
	bet *= 2
	doubled = true
	busy = true
	refresh()
	player.append(_draw_card())
	await _deal_to(_player_spot(2), player.back())
	player_total.text = _hand_text(player)
	await _finish()

## Reveals the hole card, plays the dealer's hand and pays out.
func _finish() -> void:
	busy = true
	refresh()
	await wait(0.4)
	if hole_card:
		_show_face(hole_card, true)
		GameAudio.sfx("Select_SFX")
	dealer_total.text = _hand_text(dealer)
	var p := total(player)
	var player_natural := natural(player) and not doubled
	if p <= 21 and not player_natural:
		while total(dealer) < 17:
			await wait(0.55)
			dealer.append(_draw_card())
			await _deal_to(_dealer_spot(dealer.size() - 1), dealer.back())
			dealer_total.text = _hand_text(dealer)
	var d := total(dealer)
	var paid := 0
	var text := ""
	if player_natural and not natural(dealer):
		paid = bet + bet * 3 / 2
		text = "Blackjack! You win %s." % money(paid - bet)
	elif natural(dealer) and not player_natural:
		text = "Dealer has blackjack. The house wins."
	elif p > 21:
		text = "Bust. The house wins."
	elif d > 21:
		paid = bet * 2
		text = "Dealer busts with %d. You win %s!" % [d, money(bet)]
	elif p > d:
		paid = bet * 2
		text = "%d beats %d. You win %s!" % [p, d, money(bet)]
	elif p == d:
		paid = bet
		text = "Push at %d. Your bet comes back." % p
	else:
		text = "%d beats %d. The house wins." % [d, p]
	settle(bet, paid)
	say(text, WIN if paid > bet else PAPER)
	in_hand = false
	busy = false
	refresh()
	if deal_button:
		deal_button.grab_focus()

# ------------------------------------------------------------------ seats
## Six bays round the curved side, wide enough apart for the biggest trucks side by side.
func seat_spots() -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	for i in 6:
		out.append(bay(deg_to_rad(-80.0 + 32.0 * i), 15.5))
	return out

func default_seat() -> int:
	return 3

func dealer_spot() -> Transform3D:
	return bay(PI, 4.2)

func has_dealer() -> bool:
	return true

func _seated() -> void:
	var turn := seat_turn()
	player_total.position = turn * Vector3(4.4, TOP + 1.6, 3.6)
	dealer_total.position = turn * Vector3(1.6, TOP + 1.6, 3.6)

# ------------------------------------------------------------------ screen
func title() -> String:
	return "BLACKJACK"

## Behind the parked car, above it (under the casino ceiling), looking down over the table.
func view() -> Array:
	return [Vector3(14.0, 8.5, -2.0), Vector3(1.5, 0.0, -4.2)]

func greeting() -> String:
	return "Pick a stake and deal. Blackjack pays 3 to 2; the dealer stands on 17."

func _build_actions(row: HBoxContainer) -> void:
	deal_button = big_button("DEAL", _deal, 120.0)
	row.add_child(deal_button)
	main_button = deal_button

func _build_controls(column: VBoxContainer) -> void:
	column.add_child(caption("PLAY"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	column.add_child(row)
	hit_button = button("HIT", _hit)
	stand_button = button("STAND", _stand)
	double_button = button("DOUBLE", _double)
	for b in [hit_button, stand_button, double_button]:
		b.custom_minimum_size = Vector2(74, 28)
		row.add_child(b)

func _closed_screen() -> void:
	_clear_cards()
	deal_button = null
	hit_button = null
	stand_button = null
	double_button = null

func close() -> void:
	if in_hand:
		say("Finish the hand first.", RED)
		return
	super.close()

func _refresh_game() -> void:
	var playing := in_hand and not busy
	hit_button.disabled = not playing
	stand_button.disabled = not playing
	double_button.disabled = not playing or player.size() != 2 or bet > int(Campaign.state.money)
	deal_button.disabled = in_hand or busy
	leave_button.disabled = in_hand or busy
