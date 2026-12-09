extends Node3D
## One positional voice per sound on a vehicle. Each mounted copy releases its own claim.
const Voice := preload("res://race/spatial_voice.gd")
var voices := {}
var claims := {}
var last_shot := {}

func loop(key: String, sample: AudioStream, source: Node, active: bool, volume: float, elapsed := 0.0) -> void:
	var owners: Dictionary=claims.get(key,{})
	if active: owners[source.get_instance_id()]=true
	else: owners.erase(source.get_instance_id())
	claims[key]=owners
	var voice: AudioStreamPlayer3D=voices.get(key)
	if owners.is_empty():
		if voice: voice.stop()
		return
	if not active or (voice and voice.playing): return
	if not voice:
		voice=Voice.new()
		add_child(voice)
		voices[key]=voice
	voice.start(sample,global_position,volume,20,200,self,elapsed)

func silence() -> void:
	for voice in voices.values(): voice.stop()
	claims.clear()

func new_shot(key: String) -> bool:
	var time:=Time.get_ticks_msec()
	if time-int(last_shot.get(key,-1000))<30: return false
	last_shot[key]=time
	return true
