// A distant nuclear blast drawn on one camera-facing card (nemesis_sign.gd places and scales it):
// flash, fireball, then a mushroom cloud that climbs, spreads and cools from orange to smoke.
// UV x runs across the card, y from the top; the card's bottom edge sits on the sea.
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;

uniform float t = 0.0;      // seconds since detonation
uniform float fade = 1.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int k = 0; k < 5; k++) {
		v += a * noise(p);
		p *= 2.03;
		a *= 0.5;
	}
	return v;
}

void fragment() {
	vec2 p = vec2(UV.x - 0.5, 1.0 - UV.y);
	float rise = smoothstep(0.0, 16.0, t);
	float grow = smoothstep(0.0, 10.0, t);

	// billowing detail, rolling upward and outward over time
	float n = fbm(p * 7.0 + vec2(0.0, -t * 0.09));
	float fine = fbm(p * 19.0 + vec2(t * 0.03, -t * 0.15));

	// cap: a flattened ball that climbs and spreads
	vec2 cap_c = vec2(0.0, 0.06 + 0.52 * rise);
	vec2 cap_r = vec2(0.05 + 0.20 * grow, 0.045 + 0.10 * grow);
	float cap = length((p - cap_c) / cap_r) + 0.55 * (0.5 - n) + 0.15 * (0.5 - fine);
	float cap_a = 1.0 - smoothstep(0.85, 1.0, cap);

	// stem: narrow column from the sea up into the cap, a little wider at the bottom
	float below = clamp(1.0 - p.y / max(cap_c.y, 0.001), 0.0, 1.0);
	float stem_w = (0.018 + 0.028 * grow) * (0.8 + 0.6 * below * below) * (1.0 + 0.4 * (n - 0.5));
	float stem_a = (1.0 - smoothstep(stem_w * 0.6, stem_w, abs(p.x)))
		* step(p.y, cap_c.y) * smoothstep(0.3, 2.0, t);

	// base surge of spray along the water
	float surge_r = 0.04 + 0.34 * smoothstep(0.0, 14.0, t);
	float surge = length(vec2(p.x / surge_r, p.y / (0.03 + 0.04 * grow))) + 0.5 * (0.5 - n);
	float surge_a = (1.0 - smoothstep(0.8, 1.0, surge)) * (1.0 - 0.75 * smoothstep(12.0, 32.0, t));

	float a = max(cap_a, max(stem_a, surge_a));

	// colour: fire inside early, smoke lit from above later
	float inner = clamp(1.0 - cap, 0.0, 1.0);
	vec3 smoke = mix(vec3(0.36, 0.32, 0.30), vec3(0.88, 0.83, 0.77), n * 0.7 + fine * 0.3);
	smoke *= mix(0.65, 1.1, smoothstep(cap_c.y - cap_r.y, cap_c.y + cap_r.y, p.y));
	vec3 fire = mix(vec3(1.0, 0.32, 0.04), vec3(1.0, 0.92, 0.62), inner);
	float heat = clamp(1.0 - t / 7.0, 0.0, 1.0);
	float glow = clamp(heat * 1.3 + 0.45 * inner * inner * clamp(1.0 - t / 25.0, 0.0, 1.0), 0.0, 1.0);
	vec3 col = mix(smoke, fire, glow * step(0.0, cap_a + stem_a * 0.5 - 0.01));
	col = mix(col, vec3(0.80, 0.82, 0.86), surge_a * (1.0 - cap_a) * 0.8);

	// the flash and its halo
	float d = length(p - vec2(0.0, 0.05));
	float flash = exp(-t * 3.5);
	float flash_a = flash * (1.0 - smoothstep(0.0, 0.10 + 0.45 * (1.0 - flash), d));
	float halo = exp(-t * 1.1) * exp(-d * 7.0) * 0.85;
	float light = clamp(flash_a + halo, 0.0, 1.0);
	col = mix(col, vec3(1.0, 0.97, 0.90), light);
	a = max(a, light);

	ALBEDO = col;
	ALPHA = clamp(a, 0.0, 1.0) * fade;
}
