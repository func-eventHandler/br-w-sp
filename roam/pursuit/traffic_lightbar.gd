extends Node3D

# PoliceTraffic's two cast members alternate every five frames of its 32 Hz clock.
# Both keep their original UVs in the shared PoliceSiren texture.
func fit(roof: Vector3, width: float) -> void:
	position=roof
	scale=Vector3.ONE*(width/1.696)
	blink()

func blink() -> void:
	var right_on:=int(Time.get_ticks_msec()/156)%2==0
	$PoliceTrafficSirenRight.visible=right_on
	$PoliceTrafficSirenLeft.visible=not right_on
