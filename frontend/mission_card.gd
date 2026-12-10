extends RefCounted

static func draw_on(ui, kind: String, mission_id: String) -> void:
	var graphics = ui.art
	var interface := preload("res://frontend/marker_interface.gd")
	var daily := kind == "DailyChallenge"
	var text_id := "DailyChallenge" if daily else mission_id
	graphics.put(kind+"Briefing")
	graphics.put(kind+"HeaderBar")
	field(ui,kind+"HeaderText",Campaign.text_for(text_id+"Title").to_upper(),18,interface.INK)
	field(ui,kind+"DescriptionText",Campaign.text_for(text_id+"Story"),14,interface.INK,"body",HORIZONTAL_ALIGNMENT_LEFT,true)
	for section in ["Goal","Reward","Unlock"]:
		field(ui,kind+section+"HeaderText",Campaign.text_for(kind+section+"HeaderText"),18,interface.INK)
	field(ui,kind+"GoalText",Campaign.text_for(text_id+"Mission"),16,interface.RED,"body")
	field(ui,kind+"RewardText",interface.currency(Campaign.events[mission_id].PrizeMoney),16,interface.RED,"body")
	var reward := "SpecialMissionAlreadyUnlocked"
	if mission_id == "SpecialMissionTank":
		reward = mission_id
	elif mission_id in Campaign.EXTRA_MISSIONS:
		reward = "SpecialMissionNoUnlock"
	elif not mission_id in Campaign.state.specials:
		if mission_id in ["SpecialMissionBridge","SpecialMissionDock","SpecialMissionTunnel"]:
			reward = "SpecialMissionUnlockArea"
		elif mission_id in ["SpecialMissionSpeedBoat","SpecialMissionCoastGuard","SpecialMissionConvoy","SpecialMissionDogfight"]:
			reward = "SpecialMissionUnlockSpecialMission"
		else:
			reward = "SpecialMissionUnlockCar"
	var unlock := Campaign.text_for(reward)
	if daily:
		var record = Campaign.state.daily_result
		unlock = "%d:%02d.%02d" % [int(record)/60000,int(record)/1000%60,int(record)/10%100] if str(record).is_valid_int() else Campaign.text_for("DailyChallengeNotPlayed")
		graphics.put("DailyChallengeResultStamp","StampCleared" if Campaign.state.daily_date == Time.get_date_string_from_system() else "StampNew")
	field(ui,kind+"UnlockText",unlock,16,interface.RED,"body")


static func field(ui, key: String, caption: String, pixels: int, tint: Color, style := "display", align := HORIZONTAL_ALIGNMENT_LEFT, wrap := false) -> void:
	ui.write(caption,ui.art.bounds(key),pixels,tint,style,align,wrap)
