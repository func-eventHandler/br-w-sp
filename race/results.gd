extends "res://frontend/marker_interface.gd"

signal retry
signal next
signal returned
var stamp_clock := 0.0
var first_stamp := false
var prestige_stamp := false
var won := false
var prestige := false
var defense_summary := false
var is_special := false

func present(race, stamped: bool) -> void:
	var id: String = race.track_id
	var row: Dictionary = race.event
	var result: Dictionary = race.result
	won = result.get("won",false)
	prestige = result.get("prestige",false)
	var custom := id == "EditorTrack"
	is_special = not custom and not str(row.Ticket).begins_with("Ticket")
	header(("DailyChallenge" if id.begins_with("DailyChallenge") else "SpecialMission") if is_special else "Results")
	if race.defense:
		defense_summary=true
		var state: Dictionary=race.defense.state
		var stem:="ResultsTicketBig"
		art.put(stem)
		write("CORE DEFENSE",Rect2(272,117,277,37),28,PAPER)
		field(stem+"GoalText","REACTOR LOST",20)
		for line in [["Reward","WAVE REACHED",str(state.wave)],["CashBonus","HOSTILES DESTROYED",str(state.kills)],["Total","SALVAGE LEFT",str(state.bank)]]:
			var key:=stem+str(line[0])
			field(key+"Text",line[1],20)
			write(line[2],art.bounds(key+"MoneyText"),26,RED,"display",HORIZONTAL_ALIGNMENT_RIGHT)
	elif is_special:
		var kind := "DailyChallenge" if id.begins_with("DailyChallenge") else "SpecialMission"
		preload("res://frontend/mission_card.gd").draw_on(self,kind,id)
	else:
		var stem := "ResultsTicketBig"
		art.put(stem)
		if not custom: art.put(stem+"Event",str(row.Ticket))
		art.put(stem+"Status","TicketBigCleared" if id in Campaign.state.wins else "TicketBigNew")
		if id in Campaign.state.prestige:
			art.put(stem+"Prestige","TicketBigPrestigeCleared")
		if id in Campaign.state.packages:
			art.put(stem+"HiddenPackage")
		write(str(row.Title).to_upper(),Rect2(272,117,277,37),28,PAPER)
		field(stem+"GoalText",Campaign.text_for("GameModeGoal"+str(row.GameMode)).strip_edges().replace("   "," ").to_upper(),20)
		var ms := int(row.PrestigeTarget)
		field(stem+"PrestigeGoalText","FINISH UNDER %02d:%02d.%02d" % [ms/60000,ms/1000%60,ms/10%100],20)
		var cash := int(result.get("cash",0))
		var reward := int(row.PrizeMoney) if won else 0
		for line in [["Reward",reward],["CashBonus",cash],["Total",cash+reward]]:
			var key := stem+str(line[0])
			field(key+"Text",Campaign.text_for(key+"Text").replace("   "," "),20)
			write(currency(int(line[1])),art.bounds(key+"MoneyText"),40 if line[0]=="Total" else 20,RED,"display",HORIZONTAL_ALIGNMENT_RIGHT)
	hotspot("LeftButton","RetryButton","Retry",func(): retry.emit(),true,DIM)
	if is_special or custom:
		hotspot("RightButton","NextButton","Next",func(): returned.emit(),true,DIM)
	else:
		hotspot("RightButton","ContinueButton","Continue",func(): next.emit(),true,DIM)
	stamp_clock = 3.0 if stamped else 0.0
	if not stamped:
		GameAudio.sfx("TrialSucces_SFX" if won else "TrialFailure_SFX")

func field(key: String, caption: String, pixels: int) -> void:
	write(caption,art.bounds(key),pixels,INK)

func _process(delta: float) -> void:
	if defense_summary: return
	var silent := stamp_clock >= 3.0
	stamp_clock += delta
	if not first_stamp and stamp_clock >= 1.5:
		first_stamp = true
		art.put("SpecialMissionResultStamp" if is_special else "ResultResultGoalStamp","StampCleared" if won else "StampFailed")
		if not silent: GameAudio.sfx("Stamp_SFX")
	if not prestige_stamp and prestige and not is_special and stamp_clock >= 2.0:
		prestige_stamp = true
		art.put("ResultResultPrestigeStamp","StampCleared")
		if not silent: GameAudio.sfx("Stamp_SFX")

