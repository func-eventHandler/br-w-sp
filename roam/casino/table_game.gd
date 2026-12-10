extends Node3D
## Shared base for the casino's drive-up games (roulette, blackjack, slots, money wheel, races).
## open() takes over the camera and shows a betting panel on the right; `closed` fires when the
## player leaves. Bets come out of Campaign.state.money and every result is added to
## Campaign.state.casino_net, so the $1,000,000,000 trophy only counts money earned outside.
## Subclasses override title(), view() and _build_controls(), and set `busy` while a round runs.
##
## Seats: every table has bays for six vehicles round it (seat_spots), so players in a shared
## session can see each other at the table, and a dealer car (dealer_spot). view() is written for
## the default seat; open() turns it round the table to the seat the player drove into, and
## seat_turn() lets a game turn the player's own props (cards) the same way.

signal closed

const Kit := preload("res://roam/casino/mesh_kit.gd")
const Fonts := preload("res://frontend/fonts/fonts.gd")
const STAKES := [1000,2500,5000,10000,25000,50000,100000]
const INK := Color("#151313")
const PAPER := Color("#e3d9be")
const RED := Color("#a8211d")
const GOLD := Color(0.86, 0.66, 0.26)
const WIN := Color(1.0, 0.85, 0.35)

## Seat the local player is in (index into seat_spots()), or -1 for a game without seats.
var seat := -1
## Who sits where: "" empty, "player" the local player, "ai" a house player. Multiplayer can put
## peer ids here; games read it to deal everyone in.
var occupants: Array = []
var camera: Camera3D
var ui: CanvasLayer
var stake := 3
## True while a round is running: the controls are disabled and the player cannot leave.
var busy := false
var controls: Array[Button] = []
var balance_label: Label
var stake_label: Label
var result_label: Label
var leave_button: Button
## The button that gets focus when the screen opens and after each round.
var main_button: Button

# ------------------------------------------------------------------ overrides
func title() -> String:
	return "CASINO"

## Camera position and look-at point in this node's local space.
func view() -> Array:
	return [Vector3(0, 10, -16), Vector3.ZERO]

func greeting() -> String:
	return "Pick a stake and play."

## Where vehicles park round the table, in this node's space: origin at the bay marker (about where
## a car's centre stops), -Z facing the table. Empty for games without seats.
func seat_spots() -> Array[Transform3D]:
	return []

## The seat view() was written for.
func default_seat() -> int:
	return 0

## Where the dealer car parks (same convention), or an identity basis at the origin for none.
func dealer_spot() -> Transform3D:
	return Transform3D()

func has_dealer() -> bool:
	return false

## A bay marker facing the point `at` (table space) from `angle` (radians, from +X toward -Z)
## and `reach` metres out.
static func bay(angle: float, reach: float, at := Vector3.ZERO) -> Transform3D:
	var spot := at + Vector3(cos(angle), 0.0, -sin(angle)) * reach
	return Transform3D(Basis(Vector3.UP, angle + PI * 0.5), spot)

## Rotation about the table's vertical axis from the default seat to the current one.
func seat_turn() -> Basis:
	var spots := seat_spots()
	if seat < 0 or seat >= spots.size():
		return Basis.IDENTITY
	var a: Vector3 = spots[default_seat()].origin
	var b: Vector3 = spots[seat].origin
	return Basis(Vector3.UP, atan2(-b.z, b.x) - atan2(-a.z, a.x))

## Adds the game's own controls to the panel column (between the balance and the result line).
func _build_controls(_column: VBoxContainer) -> void:
	pass

## Game-specific refresh after the shared labels have been updated.
func _refresh_game() -> void:
	pass

# ------------------------------------------------------------------ money
func stake_amount() -> int:
	return int(STAKES[stake])

## Takes `amount` from the player's money, or says why not and returns false.
func take(amount: int) -> bool:
	if amount > int(Campaign.state.money):
		say("Not enough money for that bet.", RED)
		return false
	Campaign.state.money -= amount
	return true

## Settles a round: `bet` was taken earlier, `paid` (stake included) goes back to the player.
func settle(bet: int, paid: int) -> void:
	if paid > 0:
		Campaign.state.money += paid
		GameAudio.sfx("CashPickUp_SFX")
	Campaign.state.casino_net = int(Campaign.state.get("casino_net", 0)) + paid - bet
	Campaign.save()

static func money(amount: int) -> String:
	return preload("res://frontend/marker_interface.gd").currency(amount)

# ------------------------------------------------------------------ screen
func open(view_parent: Node, seat_index := -1) -> void:
	seat = seat_index
	var spots := seat_spots()
	if occupants.size() != spots.size():
		occupants.resize(spots.size())
		occupants.fill("")
	if seat >= 0 and seat < occupants.size():
		occupants[seat] = "player"
	_seated()
	camera = Camera3D.new()
	camera.fov = 55.0
	camera.far = 1500.0
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(camera)
	var pose := view()
	var turn := seat_turn()
	camera.look_at_from_position(global_transform * (turn * pose[0]), global_transform * (turn * pose[1]), Vector3.UP)
	camera.make_current()
	ui = CanvasLayer.new()
	ui.layer = 6
	view_parent.add_child(ui)
	_build_screen()
	refresh()
	say(greeting(), PAPER)
	if main_button:
		main_button.grab_focus()

func close() -> void:
	if busy or ui == null:
		return
	GameAudio.sfx("Select_SFX")
	ui.queue_free()
	ui = null
	camera.queue_free()
	camera = null
	controls.clear()
	main_button = null
	if seat >= 0 and seat < occupants.size() and occupants[seat] == "player":
		occupants[seat] = ""
	_closed_screen()
	closed.emit()

## Subclasses drop references to their own controls here.
func _closed_screen() -> void:
	pass

## Called when the player sits down, before the screen is built (seat is set).
func _seated() -> void:
	pass

func is_open() -> bool:
	return ui != null

func _unhandled_input(event: InputEvent) -> void:
	if ui == null:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		close()

func style(fill: Color, border := Color.TRANSPARENT) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = border
	box.set_border_width_all(2 if border.a > 0.0 else 0)
	box.set_content_margin_all(3)
	return box

func button(text: String, action: Callable, toggle := false) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = toggle
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_font_override("font", Fonts.DISPLAY)
	b.add_theme_font_size_override("font_size", 17)
	b.add_theme_stylebox_override("normal", style(PAPER))
	b.add_theme_stylebox_override("hover", style(PAPER.lightened(0.25)))
	b.add_theme_stylebox_override("pressed", style(RED))
	b.add_theme_stylebox_override("hover_pressed", style(RED.lightened(0.12)))
	b.add_theme_stylebox_override("focus", style(Color.TRANSPARENT, GOLD))
	b.add_theme_stylebox_override("disabled", style(Color(0.45, 0.43, 0.4)))
	for key in ["font_color", "font_hover_color", "font_focus_color"]:
		b.add_theme_color_override(key, INK)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_hover_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_disabled_color", Color(0.25, 0.25, 0.25))
	b.pressed.connect(action)
	b.focus_entered.connect(func(): GameAudio.sfx("Rollover_SFX", -20))
	controls.append(b)
	return b

## A large action button (SPIN, DEAL, LEAVE ...).
func big_button(text: String, action: Callable, width := 120.0) -> Button:
	var b := button(text, action)
	b.custom_minimum_size = Vector2(width, 32)
	b.add_theme_font_size_override("font_size", 22)
	return b

func label(text: String, size: int, colour := PAPER, font: Font = Fonts.DISPLAY) -> Label:
	var line := Label.new()
	line.text = text
	line.add_theme_font_override("font", font)
	line.add_theme_font_size_override("font_size", size)
	line.add_theme_color_override("font_color", colour)
	return line

## "TITLE  <  value  >". Returns [row, value label].
func stepper(caption_text: String, down: Callable, up: Callable) -> Array:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var caption := label(caption_text, 14, Color(PAPER, 0.7))
	caption.custom_minimum_size = Vector2(62, 0)
	row.add_child(caption)
	var minus := button("<", down)
	minus.custom_minimum_size = Vector2(26, 24)
	row.add_child(minus)
	var value := label("", 20, Color.WHITE)
	value.custom_minimum_size = Vector2(96, 0)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(value)
	var plus := button(">", up)
	plus.custom_minimum_size = Vector2(26, 24)
	row.add_child(plus)
	return [row, value]

func caption(text: String) -> Label:
	return label(text, 14, Color(PAPER, 0.7))

func _build_screen() -> void:
	var panel := PanelContainer.new()
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -262.0
	var back := style(Color(INK, 0.9))
	back.set_content_margin_all(12)
	panel.add_theme_stylebox_override("panel", back)
	ui.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 5)
	panel.add_child(column)
	column.add_child(label(title(), 34, GOLD))
	balance_label = label("", 18)
	column.add_child(balance_label)
	_build_controls(column)
	var stake_row: Array = stepper("STAKE", func(): _step_stake(-1), func(): _step_stake(1))
	column.add_child(stake_row[0])
	stake_label = stake_row[1]
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 6)
	column.add_child(actions)
	_build_actions(actions)
	leave_button = big_button("LEAVE", close, 100.0)
	actions.add_child(leave_button)
	result_label = label("", 15, PAPER, Fonts.BODY)
	result_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	result_label.custom_minimum_size = Vector2(0, 40)
	column.add_child(result_label)
	_build_footer(column)

## The main action buttons, left of LEAVE. Set main_button here.
func _build_actions(_row: HBoxContainer) -> void:
	pass

## Anything under the result line (history, pay table).
func _build_footer(_column: VBoxContainer) -> void:
	pass

func _step_stake(step: int) -> void:
	stake = clampi(stake + step, 0, STAKES.size() - 1)
	refresh()

func say(text: String, colour: Color) -> void:
	if result_label:
		result_label.text = text
		result_label.add_theme_color_override("font_color", colour)

func refresh() -> void:
	if ui == null:
		return
	balance_label.text = "BALANCE  " + money(int(Campaign.state.money))
	stake_label.text = money(stake_amount())
	for b in controls:
		b.disabled = busy
	_refresh_game()

## Waits `seconds` of game time (used to pace card deals and reels).
func wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, false).timeout

## A flat, unshaded text label for the 3D props.
static func text3d(text: String, size: int, pixel: float, colour: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = Fonts.DISPLAY
	l.font_size = size
	l.pixel_size = pixel
	l.modulate = colour
	l.outline_size = 0
	l.shaded = false
	l.double_sided = false
	return l

static func add_mesh(mesh: Mesh, material: Material, parent: Node3D) -> MeshInstance3D:
	var view_node := MeshInstance3D.new()
	view_node.mesh = mesh
	view_node.material_override = material
	view_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(view_node)
	return view_node

## Static collision from a kit mesh (the game props are solid to the player's car).
static func add_collision(mesh: ArrayMesh, parent: Node3D) -> void:
	var body := StaticBody3D.new()
	body.set_collision_layer_value(18, true)
	var shape := mesh.create_trimesh_shape()
	shape.backface_collision = true
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	parent.add_child(body)
