shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;
uniform sampler2D atlas : source_color, repeat_enable;
uniform float row = 0.0;
void fragment() {
	vec4 tex = texture(atlas,vec2(UV.x+TIME*0.32,UV.y+row*0.125));
	ALBEDO = tex.rgb;
	ALPHA = tex.a;
}

