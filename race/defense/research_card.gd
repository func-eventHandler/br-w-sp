extends Button
## The compact two-line layout leaves the whole card available to mouse or keyboard.
const ICONS := preload("res://race/defense/research_icons.png")
const ART_IDS := ["BR5_MachineGun", "CD_Rusty", "MiniGun", "DualMiniGun", "CD_Gatling", "BR5_RocketLauncher", "BR5_MissileLauncher", "BR5_StrikerLauncher", "BR5_HomingMissiles", "BR5_HeavyMachineGun", "CD_Marksman", "CD_Executioner", "BR5_ShotGun", "CD_Dualbarrel", "FlameThrower", "CD_Zapper", "BR5_EnergyGun", "CD_Beam", "BR5_Laser", "BR5_RailGun", "Nissan", "Bullet350", "Eclipse", "ViceV80", "BR5_Kodai", "Sunstorm", "BR5_Viper", "FordGT", "AudiR8", "BR5_Macari", "BR5_Panini", "Rebel", "BR5_Ichiban", "Rally7", "BR5_Eagle", "Corvette", "Hound", "BR5_Juggernaut", "BR5_Rhino", "BR5_Bison", "MonsterTruck", "BigTruck", "Fennek", "Tank", "BR5_Taurus", "BR5_Scud", "PetiteXs", "BR5_Meister", "BR5_Spear", "BR5_ForceZ", "BR5_Jester", "core", "gun", "sam"]
const SALVAGE := Color("#fff1ac")
const INSTALLED := Color("#a3f9f1")
const LOCKED := Color("#8391a0")
const TEXT := Color("#f0f3f6")
const SUBTEXT := Color("#c1c3c6")
static var enamel: GradientTexture2D
var caption: String
var family: String
var cost_label: String
var illustration: String
var available: bool
var installed: bool
var affordable: bool

var deny_left:=0.0

func deny() -> void:
	deny_left=1
	GameAudio.sfx("CountDownWarning_SFX",-8)
	set_process(true)
	queue_redraw()

func _ready() -> void:
	pivot_offset=size*.5
	resized.connect(func(): pivot_offset=size*.5)
	mouse_entered.connect(func(): set_process(true))
	mouse_exited.connect(func(): set_process(true))
	set_process(false)

func _process(dt:float) -> void:
	var target:=1.055 if is_hovered() else 1.0
	scale=Vector2.ONE*lerpf(scale.x,target,1-exp(-20*dt))
	z_index=1 if is_hovered() else 0
	deny_left=maxf(0,deny_left-dt)
	queue_redraw()
	if absf(scale.x-target)<.001 and deny_left==0:
		scale=Vector2.ONE*target
		set_process(false)

func _init() -> void:
	flat=true
	texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	for state in ["normal","hover","pressed","disabled","focus","hover_pressed"]:
		add_theme_stylebox_override(state,StyleBoxEmpty.new())
	if not enamel:
		var ramp:=Gradient.new()
		ramp.offsets=PackedFloat32Array([0.0,0.43,0.60,0.84,1.0])
		ramp.colors=PackedColorArray([Color("#050607"),Color("#010306"),Color("#031122"),Color("#043263"),Color("#064a86")])
		enamel=GradientTexture2D.new()
		enamel.gradient=ramp
		enamel.width=4
		enamel.height=64
		enamel.fill_from=Vector2(0,0)
		enamel.fill_to=Vector2(0,1)

func _draw() -> void:
	var rect:=Rect2(Vector2.ZERO,size)
	var highlighted:=is_hovered() or has_focus()
	var readable:=available or installed or highlighted
	var shade:=Color.WHITE if readable else Color("#768493")
	draw_texture_rect(enamel,rect,false,shade)
	var edge:=Color("#b8c5d3") if highlighted else Color("#626970") if readable else Color("#464c53")
	if deny_left>0:
		draw_rect(rect,Color(0.9,.05,.04,.48*minf(1,deny_left*4)))
		edge=Color("#ff6857")
	draw_rect(rect.grow(-0.5),edge,false,1)
	draw_rect(rect.grow(-1.5),Color("#202831"),false,1)
	var font:=ThemeDB.fallback_font
	var header_color:=SUBTEXT if readable else LOCKED
	var ink:=INSTALLED if installed else SALVAGE
	if not affordable and available: ink=Color("#efad87")
	if not readable: ink=LOCKED
	draw_string(font,Vector2(5,14),family,HORIZONTAL_ALIGNMENT_LEFT,-1,12,header_color)
	var cost_width:=font.get_string_size(cost_label,HORIZONTAL_ALIGNMENT_LEFT,-1,12).x
	draw_string(font,Vector2(size.x-5-cost_width,14),cost_label,HORIZONTAL_ALIGNMENT_LEFT,-1,12,ink)
	var index:=ART_IDS.find(illustration)
	var icon_rect:=Rect2(5,20,43,size.y-24)
	if index>=0:
		var cell:=Vector2i(index%8,index/8)
		draw_texture_rect_region(ICONS,icon_rect,Rect2(Vector2(cell)*Vector2(160,96),Vector2(160,96)),shade)
	else:
		var icon:=preload("res://race/art/Repair.png") if illustration=="repair" else preload("res://race/art/Ammo.png")
		var h:=icon_rect.size.y
		draw_texture_rect(icon,Rect2(icon_rect.get_center()-Vector2.ONE*h*.5,Vector2.ONE*h),false,shade)
	var name_size:=14
	var space:=size.x-54.0
	while name_size>11 and font.get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,name_size).x>space:
		name_size-=1
	draw_string(font,Vector2(50,40),caption,HORIZONTAL_ALIGNMENT_LEFT,space,name_size,TEXT if readable else LOCKED)
