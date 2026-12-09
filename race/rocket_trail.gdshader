shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, cull_disabled;
uniform sampler2D ribbon : source_color, repeat_enable, filter_linear;
uniform sampler2D falloff : source_color, repeat_disable, filter_linear;
uniform float opacity = 1.0;
void fragment() {
	vec4 grain = texture(ribbon, UV);
	vec4 tint = texture(falloff, UV2);
	ALBEDO = grain.rgb * tint.rgb;
	ALPHA = grain.a * tint.a * opacity;
}
