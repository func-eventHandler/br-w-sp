extends SubViewport

## Director writes the user's statistics and trophies into 512×512 textures
## and puts those textures on the text planes in Menu. Keep the same UVs.
func build(page: String) -> void:
	size = Vector2i(512,512)
	transparent_bg = true
	disable_3d = true
	render_target_update_mode = SubViewport.UPDATE_ONCE
	if page == "Stats":
		var values := Campaign.statistics()
		for i in values.size():
			label(Campaign.text_for("Stats%d" % (i+1)).to_upper(),Rect2(25,i*22,350,22),16,Color.WHITE)
			var result := label(str(values[i]),Rect2(340,i*22,167,22),16,Color.WHITE)
			result.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	else:
		var earned := Campaign.trophies()
		for i in earned.size():
			var tint := Color.WHITE if earned[i] else Color("#a4a4a4")
			var top := 4+i*32
			label(Campaign.text_for("TrophyHeader%d" % (i+1)).to_upper(),Rect2(5,top,390,16),15,tint)
			label(Campaign.text_for("TrophySub%d" % (i+1)),Rect2(5,top+16,448,14),11,tint)
			var icon := TextureRect.new()
			icon.texture = preload("res://frontend/art/TrophyCompleted_Texture.png") if earned[i] else preload("res://frontend/art/TrophyOpen_Texture.png")
			icon.position = Vector2(455,top-6)
			add_child(icon)

func label(caption: String, rect: Rect2, pixels: int, tint: Color) -> Label:
	var text := Label.new()
	text.text = caption
	text.position = rect.position
	text.size = rect.size
	text.add_theme_font_override("font",preload("res://frontend/fonts/NCC1701A.ttf"))
	text.add_theme_font_size_override("font_size",pixels)
	text.add_theme_color_override("font_color",tint)
	text.add_theme_color_override("font_shadow_color",Color(0,0,0,0.65))
	text.add_theme_constant_override("shadow_offset_x",1)
	text.add_theme_constant_override("shadow_offset_y",2)
	add_child(text)
	return text
