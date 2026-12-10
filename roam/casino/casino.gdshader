shader_type spatial;
render_mode unshaded, cull_disabled;

// Casino island geometry built by roam/casino/mesh_kit.gd.
// COLOR tints the surface. UV2.x is a WorldStreet atlas cell (0..15, row-major, -1 = plain
// colour) tiled with UV, and UV2.y makes the surface a neon light that ignores the sun.
uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool night = false;
uniform vec3 sun_direction = vec3(0.45, 0.75, 0.48);

varying vec3 world_normal;
varying flat float cell;
varying flat float glow;

void vertex() {
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	cell = UV2.x;
	glow = UV2.y;
}

vec3 cell_sample(float index, vec2 uv) {
	vec2 origin = vec2(mod(index, 4.0), floor(index / 4.0)) * 0.25;
	vec2 inset = vec2(4.0 / 2048.0);
	vec2 local = fract(uv) * (0.25 - 2.0 * inset) + inset;
	return textureGrad(atlas, origin + local, dFdx(uv) * 0.25, dFdy(uv) * 0.25).rgb;
}

void fragment() {
	vec3 base = COLOR.rgb;
	if (cell > -0.5) {
		base *= cell_sample(floor(cell + 0.5), UV);
	}
	float light = 0.62 + 0.45 * max(dot(world_normal, normalize(sun_direction)), 0.0);
	vec3 lit = base * light;
	if (night) {
		lit *= vec3(0.50, 0.54, 0.68);
	}
	float pulse = 0.88 + 0.12 * sin(TIME * 3.0 + UV.x * 0.7 + UV.y * 0.3);
	vec3 neon = base * (night ? 1.55 : 1.15) * pulse;
	ALBEDO = mix(lit, neon, clamp(glow, 0.0, 1.0));
}
