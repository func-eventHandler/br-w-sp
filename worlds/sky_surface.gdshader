shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

uniform sampler2D atlas : source_color, hint_default_white, filter_linear_mipmap, repeat_disable;
uniform vec4 horizon : source_color;
uniform float opacity = 1.0;
uniform bool opaque = false;
uniform float reactor_blackout = 0.0;
uniform float storm_strength = 0.0;
uniform float cloud_angle = 0.0;
varying vec3 eye_direction;

float cloud_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f*f*(3.0-2.0*f);
	vec4 h = fract(sin(dot(i,vec2(17.1,61.7))+vec4(0.0,17.1,61.7,78.8))*43758.54);
	return mix(mix(h.x,h.y,f.x),mix(h.z,h.w,f.x),f.y);
}

void vertex() {
	eye_direction = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - CAMERA_POSITION_WORLD;
}

void fragment() {
	vec4 texel = texture(atlas, UV);
	// The sky camera draws in a separate pass in Director. Join the atlas horizon
	// to the far terrain fog in Godot so distant geometry has a continuous skyline.
	float elevation = normalize(eye_direction).y;
	float clarity = smoothstep(-0.025, 0.24, elevation);
	ALBEDO = mix(horizon.rgb, texel.rgb, clarity);
	if (storm_strength > 0.001 && elevation > 0.02) {
		vec3 eye = normalize(eye_direction);
		vec2 plane = eye.xz / max(0.13,eye.y);
		float angle = cloud_angle;
		plane = mat2(vec2(cos(angle),sin(angle)),vec2(-sin(angle),cos(angle)))*plane;
		vec2 p = plane*2.0 + vec2(16.0,23.0);
		float vapour = cloud_noise(p)*0.55 + cloud_noise(p*2.1)*0.30 + cloud_noise(p*4.7)*0.15;
		ALBEDO = mix(ALBEDO,vec3(0.29,0.42,0.59),smoothstep(0.39,0.72,vapour)*storm_strength*clarity*0.72);
	}
	ALBEDO *= 1.0 - 0.92 * reactor_blackout;
	ALPHA = opacity * (opaque ? 1.0 : texel.a);
}
