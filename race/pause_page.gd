extends "res://frontend/marker_interface.gd"

func present(race) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(art)
	art.put("Stripes")
	art.put("PauseHeader")
	art.put("InterfaceStatusBodyBackground","",Color(1,1,1,0.78))
	art.put("InterfaceStatusHeaderBackGround")
	write(str(race.event.Title).to_upper(),art.bounds("InterfaceStatusHeaderText"),25,Color.WHITE,"display",HORIZONTAL_ALIGNMENT_CENTER)
	write(str(race.event.Goal),art.bounds("InterfaceStatusBodyText"),16,Color.BLACK,"body",HORIZONTAL_ALIGNMENT_CENTER,true)
	hotspot("LeftButton","RetryButton","Retry",func(): race.abort_event("",true),true,DIM)
	hotspot("CenterButton","ResumeButton","Resume",func(): race.set_pause(false),true,DIM).grab_focus()
	hotspot("RightButton","QuitButton","Quit",func(): race.abort_event(),true,DIM)
