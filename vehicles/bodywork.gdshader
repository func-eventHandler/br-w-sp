shader_type spatial;
render_mode cull_disabled;

uniform sampler2D paint : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform samplerCube reflection_map : source_color, filter_linear_mipmap;
uniform sampler2D damage_overlay : source_color, filter_linear_mipmap;
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap;
uniform sampler2D light_map : source_color, filter_linear_mipmap;
uniform bool lights_enabled = false;
uniform bool normal_enabled = false;
uniform bool damaged = false;
uniform float reflection_amount : hint_range(0.0, 10.0) = 1.0;
uniform float gloss : hint_range(0.0, 1.0) = 0.35;

void fragment() {
	// VehiclesEvents adds a second, reflection-mapped texture over the skin.
	// The original 2:1 panorama already encodes its low reflection intensity.
	vec3 reflected = normalize(mat3(INV_VIEW_MATRIX) * reflect(-VIEW, normalize(NORMAL)));
	vec4 base = texture(paint, UV);
	ALBEDO = base.rgb;
	if (normal_enabled) { NORMAL_MAP = texture(detail_normal, UV).rgb; }
	if (damaged) {
		vec4 damage = texture(damage_overlay, UV);
		ALBEDO = mix(base.rgb, damage.rgb, damage.a);
	} else {
		EMISSION = texture(reflection_map, reflected).rgb * reflection_amount;
	}
	if (lights_enabled) { EMISSION += texture(light_map, UV).rgb; }
	SPECULAR = 0.55;
	ROUGHNESS = gloss;
}
