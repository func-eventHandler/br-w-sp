shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform sampler2D diffuse : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float night = 0.0;

void fragment() {
	vec4 texel = texture(diffuse, UV);
	ALBEDO = texel.rgb * mix(vec3(1.0),vec3(0.50,0.54,0.68),night);
	ALPHA = texel.a;
}
