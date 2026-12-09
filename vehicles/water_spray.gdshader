shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_add;
uniform sampler2D splash_atlas : source_color, filter_linear_mipmap, repeat_disable;
varying float life_opacity;
void vertex() {
	mat4 face = mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	face[0].xyz *= length(MODEL_MATRIX[0].xyz);
	face[1].xyz *= length(MODEL_MATRIX[1].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * face;
	life_opacity = COLOR.a;
}
void fragment() {
	vec4 splash = texture(splash_atlas,UV);
	ALBEDO = splash.rgb;
	ALPHA = splash.a * life_opacity * 0.65;
}
