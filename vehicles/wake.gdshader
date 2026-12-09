shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform sampler2D foam : source_color, filter_linear_mipmap, repeat_disable;
varying float opacity;
void vertex() {
	opacity = INSTANCE_CUSTOM.r;
}
void fragment() {
	vec4 texel = texture(foam, UV);
	ALBEDO = texel.rgb;
	ALPHA = texel.a * opacity;
}
