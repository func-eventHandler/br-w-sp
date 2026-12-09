shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;

// Bounds in the original ViceV80 skin atlas, below the windshield lettering.
void fragment() {
	vec2 p = (UV - vec2(0.252,0.363)) / vec2(0.101,0.011);
	if (min(p.x,p.y)<0.0 || max(p.x,p.y)>1.0 || abs(p.x-0.5)<0.08) discard;
	bool blue = p.x<0.5;
	float clock = mod(floor(TIME*12.0),8.0);
	bool lit = mod(clock,2.0)<0.5 && ((clock<4.0)==blue);
	vec2 pixel = fract(p*vec2(24.0,2.0))-0.5;
	float diode = 1.0-smoothstep(0.23,0.49,length(pixel));
	vec3 lamp = blue ? vec3(0.055,0.27,1.0) : vec3(1.0,0.025,0.035);
	ALBEDO=lamp;
	EMISSION=lamp*(lit ? 2.8 : 0.0);
	ALPHA=diode*(lit ? 1.0 : 0.09);
}
