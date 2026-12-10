## Giant playing cards shared by the card tables (blackjack, poker). A card is [rank, suit] with
## rank "A", "2".."10", "J", "Q", "K" and suit "S", "H", "D", "C".

const Kit := preload("res://roam/casino/mesh_kit.gd")
const Fonts := preload("res://frontend/fonts/fonts.gd")
const TableGame := preload("res://roam/casino/table_game.gd")
const RANKS := ["A","2","3","4","5","6","7","8","9","10","J","Q","K"]
const SUITS := ["S","H","D","C"]
## Suit glyphs drawn by Label3D from the body font.
const SUIT_GLYPH := {"S": "♠", "H": "♥", "D": "♦", "C": "♣"}
const SIZE := Vector2(1.7, 2.4)

## A card lying flat, read from +X looking toward -X (turn the node to face another seat).
static func make(parent: Node3D, card: Array, face_up: bool, material: Material) -> Node3D:
	var node := Node3D.new()
	parent.add_child(node)
	var k := Kit.new()
	k.paint(Color(0.98, 0.97, 0.93))
	k.box(Vector3(-SIZE.y * 0.5, 0.0, -SIZE.x * 0.5), Vector3(SIZE.y * 0.5, 0.04, SIZE.x * 0.5))
	TableGame.add_mesh(k.commit(), material, node)
	var back := Kit.new()
	back.paint(Color(0.55, 0.06, 0.1))
	back.box(Vector3(-SIZE.y * 0.5 + 0.1, 0.041, -SIZE.x * 0.5 + 0.1), Vector3(SIZE.y * 0.5 - 0.1, 0.05, SIZE.x * 0.5 - 0.1))
	var back_view := TableGame.add_mesh(back.commit(), material, node)
	back_view.name = "Back"
	var red: bool = card[1] in ["H", "D"]
	var ink := Color(0.75, 0.05, 0.05) if red else Color(0.06, 0.06, 0.08)
	var face := Node3D.new()
	face.name = "Face"
	node.add_child(face)
	var rank := TableGame.text3d(str(card[0]), 140, 0.0075, ink)
	face.add_child(rank)
	rank.position = Vector3(-0.45, 0.06, 0.0)
	var suit := TableGame.text3d(SUIT_GLYPH[card[1]], 120, 0.0075, ink)
	suit.font = Fonts.BODY
	face.add_child(suit)
	suit.position = Vector3(0.5, 0.06, 0.0)
	for l: Label3D in [rank, suit]:
		l.basis = Basis(Vector3.UP, PI * 0.5) * Basis(Vector3.RIGHT, -PI * 0.5)
	show_face(node, face_up)
	return node

static func show_face(node: Node3D, up: bool) -> void:
	node.get_node("Face").visible = up
	node.get_node("Back").visible = not up

## A shuffled set of `decks` decks.
static func shoe(decks: int) -> Array:
	var cards: Array = []
	for d in decks:
		for s in SUITS:
			for r in RANKS:
				cards.append([r, s])
	cards.shuffle()
	return cards
