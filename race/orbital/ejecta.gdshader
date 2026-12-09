shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled, depth_draw_never;
#include "res://race/orbital/palette.gdshaderinc"
uniform float seconds;
uniform float beam_duration;
uniform float seed_phase;
varying vec3 shard_color;

void vertex() {
	vec4 rnd = INSTANCE_CUSTOM;
	float a = rnd.x*6.28318 + seed_phase;
	vec2 dir = vec2(cos(a),sin(a));
	float spark = step(0.45,rnd.w);
	float phase = seconds-max(0.0,rnd.y-0.55)*2.1;
	float period = 1.1+rnd.z*0.95;
	float cycle = floor(max(0.0,phase)/period);
	float travel = mod(max(0.0,phase),period);
	float alive = step(0.0,phase)*(1.0-step(beam_duration,seconds-travel));
	float speed = (6.0+16.0*rnd.y)*(1.0-0.12*min(cycle,3.0));
	float lift = (13.0+16.0*rnd.z)*travel-15.0*travel*travel;
	float fall = clamp((lift+0.5)*1.6,0.0,1.0);
	float size = mix(0.38+rnd.z*0.68,0.10+rnd.y*0.10,spark);
	vec3 v = VERTEX * vec3(size,size*(1.0+spark*5.0),size*0.83);
	float spin = a + travel*(4.0+rnd.x*7.0);
	v.xy = mat2(vec2(cos(spin),sin(spin)),vec2(-sin(spin),cos(spin)))*v.xy;
	vec2 horizontal = dir*(1.2+speed*travel) + vec2(-dir.y,dir.x)*sin(travel*3.0)*rnd.w;
	VERTEX = vec3(horizontal.x,lift+0.1,horizontal.y) + v * alive * fall;
	shard_color = mix(mix(vec3(0.035,0.055,0.09),vec3(0.2,0.4,0.56),NORMAL.y*0.5+0.5),vec3(0.31,0.83,1.0),spark);
}
void fragment() {
	ALBEDO = tint_plasma(shard_color);
	ALPHA = 1.0;
}
