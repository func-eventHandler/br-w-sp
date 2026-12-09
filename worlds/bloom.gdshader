shader_type canvas_item;
render_mode unshaded, blend_add;
uniform sampler2D scene : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform float brightness;
uniform float contrast;
uniform float saturation;
uniform float strength;
uniform vec2 radius;

vec3 filter_color(vec2 uv) {
	// StageGrabber downsamples before Director's AdjustColorFilter and BlurFilter.
	vec3 c = textureLod(scene, uv, 3.0).rgb;
	float luma = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(vec3(luma), c, 1.0 + saturation);
	return clamp((c - 0.5) * (1.0 + contrast) + 0.5 + brightness, 0.0, 1.0);
}

void fragment() {
	vec2 step_uv = SCREEN_PIXEL_SIZE * radius * 4.0;
	vec3 blurred = vec3(0.0);
	for (int x = -1; x <= 1; x++) {
		for (int y = -1; y <= 1; y++) {
			float weight = float((2 - abs(x)) * (2 - abs(y)));
			blurred += filter_color(SCREEN_UV + vec2(float(x),float(y)) * step_uv) * weight;
		}
	}
	COLOR = vec4(blurred * strength / 16.0, 1.0);
}
