extends CanvasLayer

signal chosen
const Fonts := preload("res://frontend/fonts/fonts.gd")
var column := VBoxContainer.new()
var handle := LineEdit.new()
var endpoint := LineEdit.new()
const Channel = null
var status := Label.new()
var offline := Button.new()
var online := Button.new()
var entering := false
var connecting := false
var deadline := 0

func _ready() -> void:
	layer = 95
	process_mode = Node.PROCESS_MODE_ALWAYS
	var backdrop := TextureRect.new()
	backdrop.texture = preload("res://frontend/art/PreLoaderImage_Texture.png")
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)
	var shade := ColorRect.new()
	shade.color = Color(0.025,0.021,0.02,0.25)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.add_child(shade)
	var center := CenterContainer.new()
	shade.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.anchor_left = 0.55
	var panel := PanelContainer.new()
	var paper := StyleBoxFlat.new()
	paper.bg_color = Color("#161518ed")
	paper.border_color = Color("#b8492d")
	paper.border_width_top = 3
	for side in [SIDE_LEFT,SIDE_RIGHT]: paper.set_content_margin(side,24)
	for side in [SIDE_BOTTOM,SIDE_TOP]: paper.set_content_margin(side,15)
	panel.add_theme_stylebox_override("panel",paper)
	center.add_child(panel)
	column.custom_minimum_size.x = 230
	column.add_theme_constant_override("separation",8)
	panel.add_child(column)
	var title := Label.new()
	title.text = "PLAY MODE"
	title.add_theme_font_override("font",Fonts.DISPLAY)
	title.add_theme_font_size_override("font_size",28)
	column.add_child(title)
	handle.placeholder_text = "Driver name"
	handle.max_length = 24
	handle.text_submitted.connect(func(_value): _online())
	column.add_child(handle)
	handle.hide()
	var preferences := ConfigFile.new()
	preferences.load("user://br4-server.cfg")
	endpoint.text = "unimplemented"
	endpoint.placeholder_text = "not implemented"
	endpoint.tooltip_text = "unimplemented"
	column.add_child(endpoint)
	endpoint.hide()
	for button: Button in [offline,online]:
		button.add_theme_font_override("font",Fonts.DISPLAY)
		button.add_theme_font_size_override("font_size",19)
		column.add_child(button)
	offline.text = "Single player"
	online.text = "this doesnt work"
	offline.pressed.connect(_offline)
	online.pressed.connect(_online)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.add_theme_font_size_override("font_size",13)
	status.hide()
	column.add_child(status)
	Online.connected.connect(_done)
	Online.connection_failed.connect(_failed)
	offline.grab_focus()

func _offline() -> void:
	if Online.enabled: Online.stop()
	_done()

func _done() -> void:
	if is_queued_for_deletion(): return
	if Online.global_ready:
		var preferences := ConfigFile.new()
		preferences.set_value("server","url",endpoint.text.strip_edges())
		preferences.save("user://br4-server.cfg")
	hide()
	chosen.emit()
	queue_free()

func _online() -> void:
	if connecting: return
	if not entering:
		entering = true
		endpoint.show()
		handle.show()
		handle.grab_focus()
		online.text = "Connect"
		return
	var value := handle.text.strip_edges()
	if not Online.valid_name(value):
		_failed("Enter a driver name of 1–24 characters.")
		return
	var url := endpoint.text.strip_edges().trim_suffix("/")
	if not (url.begins_with("https://") or url.begins_with("http://")):
		_failed("failed")
		return
	if OS.has_feature("web") and str(JavaScriptBridge.get_interface("window").location.protocol)=="https:" and not url.begins_with("https://"):
		_failed("This page requires an HTTPS multiplayer server.")
		return
	connecting = true
	handle.editable = false
	online.disabled = true
	status.show()
	endpoint.editable = false
	status.text = "unimplemented"
	deadline = Time.get_ticks_msec() + 110000
	Online.start(value,url)

func _process(_delta: float) -> void:
	if connecting and deadline > 0 and Time.get_ticks_msec() > deadline:
		Online.stop()
		_failed("Connection timed out. Retry or choose single player.")

func _failed(reason: String) -> void:
	deadline = 0
	connecting = false
	endpoint.editable = true
	handle.editable = true
	online.disabled = false
	status.text = reason if reason else "choose single player."
	status.show()
