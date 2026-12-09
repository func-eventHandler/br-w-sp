shader_type canvas_item;
render_mode unshaded;
uniform sampler2D frame : hint_screen_texture, repeat_disable, filter_linear;
uniform float exposure = 0.0;
uniform float saturation = 1.0;
uniform float warmth = 0.0;
uniform float vignette = 0.0;

void fragment() {
	vec3 rgb = texture(frame, SCREEN_UV).rgb * exp2(exposure);
	rgb *= vec3(1.0 + 0.24 * warmth, 1.0, 1.0 - 0.24 * warmth);
	float luminance = dot(rgb, vec3(0.299, 0.587, 0.114));
	rgb = mix(vec3(luminance), rgb, saturation);
	float edge = smoothstep(0.18, 0.72, length(SCREEN_UV - vec2(0.5)));
	COLOR = vec4(rgb * (1.0 - vignette * edge), 1.0);
}
