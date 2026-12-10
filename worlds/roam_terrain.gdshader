shader_type spatial;
render_mode unshaded, cull_disabled;

// Generated terrain between the merged free-roam regions. Samples tiles of the shared
// WorldStreet atlas (grass, snow, rock) with world-space tiling. COLOR.r is snow coverage.
uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool night = false;
uniform vec2 grass_cell = vec2(0.0, 0.0);
uniform vec2 snow_cell = vec2(2.0, 2.0);
uniform vec2 rock_cell = vec2(2.0, 3.0);
uniform vec3 sun_direction = vec3(0.45, 0.75, 0.48);

varying vec3 world_normal;

void vertex() {
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

vec3 cell_sample(vec2 cell, vec2 uv) {
	// fract() keeps the lookup inside one 512 px atlas cell; derivatives of the unwrapped
	// coordinate avoid the mip seam at every tile boundary.
	vec2 inset = vec2(4.0 / 2048.0);
	vec2 local = fract(uv) * (0.25 - 2.0 * inset) + inset;
	vec2 dx = dFdx(uv) * 0.25;
	vec2 dy = dFdy(uv) * 0.25;
	return textureGrad(atlas, cell * 0.25 + local, dx, dy).rgb;
}

void fragment() {
	vec2 uv = UV;
	float slope = 1.0 - clamp(world_normal.y, 0.0, 1.0);
	float rock = smoothstep(0.13, 0.26, slope);
	float snow = clamp(COLOR.r, 0.0, 1.0);
	vec3 ground = mix(cell_sample(grass_cell, uv), cell_sample(snow_cell, uv * 0.7), snow);
	vec3 albedo = mix(ground, cell_sample(rock_cell, uv * 0.5), rock);
	float light = 0.62 + 0.45 * max(dot(world_normal, normalize(sun_direction)), 0.0);
	ALBEDO = albedo * light;
	if (night) {
		ALBEDO *= vec3(0.50, 0.54, 0.68);
	}
}
