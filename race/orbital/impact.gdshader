shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, fog_disabled;
#include "res://race/orbital/palette.gdshaderinc"
uniform float seconds;
uniform float seed_phase;

uniform float radius_scale;
void vertex() {
	VERTEX.xy *= radius_scale;
	// Face the lens while retaining world depth, so cars and buildings silhouette in front.
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0],INV_VIEW_MATRIX[1],INV_VIEW_MATRIX[2],MODEL_MATRIX[3]);
}

float hash(vec2 p) {
	vec3 q = fract(p.xyx * vec3(0.1031,0.1030,0.0973));
	q += dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p) {
	vec2 i=floor(p), f=fract(p);
	f=f*f*(3.0-2.0*f);
	return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+vec2(1)),f.x),f.y);
}
void fragment() {
	float t = seconds;
	vec2 p = (UV-0.5)*2.0;
	p.y = -p.y;
	float r = length(p);
	float angle = atan(p.y,p.x);
	vec2 flow = p*7.0 + vec2(seed_phase,-t*1.7);
	float n = noise2(flow)*0.55 + noise2(flow*2.4)*0.30 + noise2(flow*6.2)*0.15;
	float grit = hash(floor(p*330.0)+floor(t*24.0));
	// A pinched horizontal cut, a hard white disk, then the torn black rim.
	bool warning = t<0.0;
	float phase = warning ? t+0.90 : t;
	float slit = step(0.0,phase)*(1.0-step(0.07,phase));
	float spread = smoothstep(0.0,0.07,phase);
	float lens = (1.0-smoothstep(0.23+0.59*spread,0.32+0.59*spread,abs(p.x)));
	float cut = lens*exp(-abs(p.y)*83.0/max(0.18,1.0-abs(p.x)));
	float expanding = step(0.07,phase)*(1.0-smoothstep(0.26,0.55,phase));
	float radius = (warning ? 0.28 : 0.83)*smoothstep(0.025,0.26,phase);
	float contour = r-radius-(n-0.50)*0.24-(grit-0.5)*0.022;
	float disc = (1.0-smoothstep(-0.035,0.00,contour))*expanding;
	float rim = exp(-abs(contour-0.035)*29.0)*expanding;
	float bloom = exp(-abs(contour-0.09)*11.0)*expanding;
	float seed = smoothstep(-1.31,-1.08,t)*(1.0-smoothstep(-0.53,-0.36,t))*exp(-max(0.0,r-0.045-n*0.06)*44.0);
	// The crown keeps churning overhead after the single ignition exposure.
	float live = smoothstep(0.17,0.55,t)*(1.0-smoothstep(5.0,5.6,t));
	vec2 cap = vec2(p.x*1.50,(p.y-0.39)*3.3);
	float edge = length(cap)+(n-0.5)*0.65 + 0.10*sin(angle*13.0+t*2.0);
	float edge_glow = exp(-abs(edge-0.68)*6.0)*live;
	float ink = (1.0-smoothstep(0.50,0.75,edge))*live;
	float hot = slit*cut + disc + seed;
	vec3 tint = mix(vec3(0.025,0.20,0.76),vec3(0.22,0.87,1.0),n);
	vec3 color = mix(tint,vec3(0.005,0.011,0.027),clamp(rim*1.4+ink*1.3,0.0,1.0));
	color = mix(color,vec3(1.0,1.0,1.0),clamp(hot*1.7,0.0,1.0));
	float a = hot+rim+bloom*0.85+slit*cut*2.5+edge_glow*0.85+ink*(0.30+0.42*n);
	ALBEDO = tint_plasma(color);
	ALPHA = clamp(a,0.0,1.0)*(1.0-smoothstep(0.88,1.0,r));
}
