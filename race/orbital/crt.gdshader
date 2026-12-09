shader_type canvas_item;
render_mode unshaded;

uniform vec3 phosphor_tint = vec3(0.52, 0.80, 1.0);
uniform float signal_loss = 0.0;
uniform float opening = 0.0;

void fragment() {
	vec2 panel = UV * 2.0 - 1.0;
	float height = max(0.014, smoothstep(0.18, 0.93, opening));
	float width = max(0.009, smoothstep(0.0, 0.23, opening));
	vec2 tube = panel / vec2(width, height);
	vec2 uv = tube * 0.5 + 0.5;
	vec3 rgb = texture(TEXTURE, clamp(uv, vec2(0.0), vec2(1.0))).rgb;
	float luma = dot(rgb, vec3(0.25, 0.62, 0.13));
	float scan = 0.94 + 0.06 * cos(uv.y * 440.0);
	float roll = 0.025 * exp(-abs(fract(uv.y - TIME * 0.25) - 0.5) * 50.0);
	vec3 phosphor = mix(luma * phosphor_tint * 1.35, rgb, 0.26) * scan + roll;
	float corners = dot(tube * tube, vec2(0.55, 0.65));
	float vignette = 1.0 - 0.56 * smoothstep(0.18, 1.12, corners);
	float mask = step(abs(panel.x), width) * step(abs(panel.y), height);
	vec3 picture = mix(phosphor_tint, phosphor * vignette, smoothstep(0.16, 0.84, opening));
	if (signal_loss > 0.0) {
		float snow = fract(sin(dot(floor(UV * vec2(320.,200.)),vec2(12.9898,78.233)) + floor(TIME*25.)) * 43758.5453);
		picture = mix(picture,phosphor_tint*snow,signal_loss);
	}
	COLOR = vec4(picture, mask * step(0.001, opening));
}
