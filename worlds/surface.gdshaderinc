uniform sampler2D diffuse : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D baked_light : hint_default_white, filter_linear_mipmap, repeat_disable;
uniform bool cutout = false;
uniform bool has_baked_light = false;
uniform float night = 0.0;
uniform bool high_effects = false;
uniform sampler2D night_emission : source_color, hint_default_black, filter_linear_mipmap, repeat_enable;
uniform float scroll_rate = 0.0;
uniform bool stepped_arrows = false;

uniform vec3 orbital_origin;
uniform vec4 orbital_color : source_color;
uniform float orbital_energy = 0.0;
varying vec3 scene_position;

void vertex() {
	scene_position = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
}

void fragment() {
	// Director moves the arrow texture one quarter turn per 150 ms.
	float shift = stepped_arrows ? -0.25 * mod(floor(TIME / 0.15), 4.0) : TIME * scroll_rate;
	vec4 texel = texture(diffuse, UV + vec2(shift, 0.0));
	if (cutout && texel.a < 0.35) {
		discard;
	}
	ALBEDO = texel.rgb;
	if (has_baked_light) { ALBEDO *= texture(baked_light, UV2).rgb; }
	if (night > 0.0) {
		ALBEDO *= mix(vec3(1.0),vec3(0.50, 0.54, 0.68),night);
		if (high_effects) { ALBEDO += night * texture(night_emission,UV).rgb; }
	}
	if (orbital_energy > 0.0) {
		vec3 offset = scene_position - orbital_origin;
		float reach = 1.0 - smoothstep(4.0,57.0,length(vec3(offset.x,offset.y*0.54,offset.z)));
		ALBEDO += orbital_color.rgb * orbital_energy * reach * reach * (0.17 + texel.rgb*0.83);
	}
}
