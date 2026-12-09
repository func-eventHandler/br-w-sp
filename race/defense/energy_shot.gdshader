shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, skip_vertex_transform;

uniform sampler2D effect_atlas : filter_linear, repeat_disable;
uniform sampler2D plasma : filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color;
uniform bool electric;
uniform float reach;
uniform float age;
uniform float phase;
varying flat float kind;

vec3 arc_point(float t, bool fork) {
	float along = fork ? mix(0.31, 0.72, t) : t;
	float meters = along * reach;
	float gate = sin(3.14159 * along) * min(1.0, reach * 0.15);
	vec2 wave = vec2(sin(meters * 0.58 + phase), cos(meters * 0.73 - phase));
	wave += 0.39 * vec2(sin(meters * 1.53 + age * 10.0), cos(meters * 1.31 + age * 9.0));
	vec2 offset = gate * 0.44 * wave;
	if (fork) {
		offset += vec2(cos(phase), sin(phase)) * sin(3.14159 * t) * min(1.15, reach * 0.055);
	}
	return vec3(offset, -meters);
}

void vertex() {
	kind = UV2.x;
	bool fork = kind > 0.5 && kind < 1.5;
	float t = UV.x;
	float bolt_length = min(reach, clamp(reach * 0.055, 2.8, 8.0));
	// The head travels down the ray and the tail catches up at the hit point.
	float travel = min(1.0, age / 0.87) * (reach + bolt_length);
	float head = min(travel + min(0.22, reach), reach);
	float tail = clamp(travel - bolt_length, 0.0, reach);
	if (kind > 1.5) {
		bool muzzle = kind > 2.5;
		float meters = muzzle ? 0.0 : (electric ? reach : head);
		vec3 center = (MODELVIEW_MATRIX * vec4(0.0, 0.0, -meters, 1.0)).xyz;
		float diameter = muzzle ? 0.85 : (electric ? 0.88 : 0.78);
		VERTEX = center + vec3((UV - 0.5) * diameter, 0.0);
	} else {
		vec3 local = electric ? arc_point(t, fork) : vec3(0.0, 0.0, -mix(tail, head, t));
		vec3 tangent = electric ? arc_point(min(1.0,t+0.012),fork)-arc_point(max(0.0,t-0.012),fork) : vec3(0.0,0.0,-1.0);
		vec3 center = (MODELVIEW_MATRIX * vec4(local,1.0)).xyz;
		vec3 side = cross(mat3(MODELVIEW_MATRIX)*tangent, -center);
		side = dot(side,side)>0.000001 ? normalize(side) : vec3(1.0,0.0,0.0);
		float width = electric ? min(1.05, 0.14 + 0.15 * reach) : 0.62;
		if (fork) { width *= electric ? 0.52 : 0.0; }
		VERTEX = center + side * ((UV.y-0.5) * width);
	}
}

void fragment() {
	vec3 core_color = mix(tint.rgb, vec3(1.0), 0.88);
	float core;
	float glow;
	if (kind > 1.5) {
		// Isolate the original four-point flash. Its black surround supplies the mask.
		vec3 flare = texture(effect_atlas, (vec2(385.0,1.0) + UV * vec2(125.0,125.0)) / vec2(1024.0,256.0)).rgb;
		float intensity = max(flare.g, flare.r);
		float fade = kind > 2.5 ? 1.0-smoothstep(0.0,0.43,age) : 1.0-smoothstep(0.72,1.0,age);
		core = smoothstep(0.28,0.92,intensity)*fade;
		glow = intensity*fade;
	} else if (electric) {
		bool fork = kind > 0.5;
		float along = UV.x * reach * (fork ? 0.41 : 1.0);
		float sweep = along * 0.19 + phase + age * 0.84;
		float mirrored = 1.0-abs(2.0*fract(sweep * 0.5)-1.0);
		// The last two columns of the original BR5 atlas contain forked lightning.
		float x = (fork ? 973.0 : 904.0) + UV.y * (fork ? 42.0 : 49.0);
		vec3 wire = texture(effect_atlas,vec2(x,mix(32.0,218.0,mirrored))/vec2(1024.0,256.0)).rgb;
		float grain = texture(plasma,vec2(along*0.16-age*1.6,UV.y*0.8+phase)).b;
		float envelope = 1.0-smoothstep(0.0,0.5,abs(UV.y-0.5));
		float ends = fork ? sin(3.14159*UV.x) : 1.0;
		float fade = ends*(1.0-smoothstep(0.64,1.0,age));
		core = smoothstep(0.12,0.85,wire.g)*fade;
		glow = (wire.b*0.94 + grain*envelope*0.47)*fade;
	} else {
		float across = abs(UV.y*2.0-1.0);
		float taper = smoothstep(0.0,0.25,UV.x)*(1.0-smoothstep(0.83,1.0,UV.x));
		float grain = texture(plasma,vec2(UV.x*1.5-age*1.6,UV.y+phase)).b;
		float fade = 1.0-smoothstep(0.78,1.0,age);
		core = exp(-48.0*across*across)*taper*fade;
		glow = exp(-4.3*across*across)*taper*(0.6+0.4*grain)*fade;
	}
	ALBEDO = mix(tint.rgb,core_color,clamp(core,0.0,1.0));
	ALPHA = clamp(glow+core,0.0,1.0);
}
