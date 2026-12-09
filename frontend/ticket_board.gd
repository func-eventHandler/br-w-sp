extends "res://frontend/marker_interface.gd"

signal chosen(id: String)
signal departed(id: String)
signal returned
signal custom_requested(document: Dictionary)
signal back
var chosen_id := ""
var after_race := false

func _ready() -> void:
	header("TicketMaster")
	for id: String in Campaign.events:
		var ticket := str(Campaign.events[id].Ticket)
		if not ticket.begins_with("Ticket") and id != "BossEnd":
			continue
		if id == "BossEnd":
			ticket = "TicketBossEnd"
		var stem := "TicketMaster"+ticket
		var active := Campaign.allowed(id)
		var tint := Color.WHITE if chosen_id == id else DIM
		if not active and id != "BossEnd":
			tint = Color(0.23,0.23,0.23)
		hotspot(stem+"Button","",str(Campaign.events[id].Title),func(): chosen.emit(id),active,tint)
		if active:
			art.put(stem+"Status","TicketCleared" if id in Campaign.state.wins or id in Campaign.state.specials else "TicketNew")
			if id != "BossEnd" or id in Campaign.state.prestige:
				art.put(stem+"Prestige","TicketPrestigeCleared" if id in Campaign.state.prestige else "TicketNew")
	if chosen_id != "":
		selected_card()
	if after_race:
		hotspot("LeftButton","BackButton","Back",func(): back.emit(),true,DIM)
		hotspot("CenterButton","ReturnToWorldButton","Return to world",func(): returned.emit(),true,DIM)
		hotspot("RightButton","StartButton","Start challenge",func(): departed.emit(chosen_id),chosen_id != "",DIM)
		return
	var custom := Button.new()
	custom.text = "Load JSON"
	custom.tooltip_text = "Race on a saved or shared track"
	custom.position = Vector2(602,403)
	custom.add_theme_font_override("font",font("display"))
	custom.add_theme_font_size_override("font_size",20)
	add_child(custom)
	custom.pressed.connect(open_custom_file)
	footer("Start",func(): back.emit(),func(): departed.emit(chosen_id),chosen_id != "","Start challenge")

func selected_card() -> void:
	var row: Dictionary = Campaign.events[chosen_id]
	var stem := "TicketMasterTicketBig"
	art.put(stem)
	art.put(stem+"Event",str(row.Ticket))
	art.put(stem+"Status","TicketBigCleared" if chosen_id in Campaign.state.wins else "TicketBigNew")
	if chosen_id in Campaign.state.packages:
		art.put(stem+"HiddenPackage")
	if chosen_id in Campaign.state.prestige:
		art.put(stem+"Prestige","TicketBigPrestigeCleared")
	write(str(row.Title).to_upper(),Rect2(558,260,169,30),18,PAPER)
	write(Campaign.text_for("GameModeGoal"+str(row.GameMode)),Rect2(596,289,178,25),14,RED)
	var ms := int(row.PrestigeTarget)
	write("%s %d:%02d.%02d" % [Campaign.text_for("PrestigeChallenge"),ms/60000,ms/1000%60,ms/10%100],Rect2(623,310,150,28),14,RED)
	write(currency(int(row.PrizeMoney)),art.bounds(stem+"PrizeMoney"),25,RED,"display",HORIZONTAL_ALIGNMENT_RIGHT)


func open_custom_file() -> void:
	var picker := FileDialog.new()
	picker.title = "Load a custom race"
	picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.filters = PackedStringArray(["*.json ; Track JSON"])
	DirAccess.make_dir_recursive_absolute("user://tracks")
	picker.current_dir = ProjectSettings.globalize_path("user://tracks")
	add_child(picker)
	picker.file_selected.connect(load_custom_file)
	picker.visibility_changed.connect(func(): 
		if not picker.visible: picker.queue_free())
	picker.popup_centered_clamped(Vector2i(550,350))

func load_custom_file(path: String) -> void:
	var doc := preload("res://frontend/editor/track_document.gd")
	var issue := "Cannot read the selected track."
	var file := FileAccess.open(path,FileAccess.READ)
	if file and file.get_length() <= 2 * 1024 * 1024:
		var value = JSON.parse_string(file.get_as_text())
		issue = doc.validate_race(value)
		if issue.is_empty():
			custom_requested.emit(value)
			return
	var alert := AcceptDialog.new()
	alert.dialog_text = issue
	add_child(alert)
	alert.confirmed.connect(alert.queue_free)
	alert.canceled.connect(alert.queue_free)
	alert.popup_centered()
