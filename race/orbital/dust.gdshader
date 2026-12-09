shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;
uniform sampler2D smoke : source_color, repeat_disable, filter_linear;
#include "res://race/orbital/palette.gdshaderinc"
uniform float seconds;
uniform float beam_duration;
uniform float seed_phase;
varying float density;
varying float heat;

void vertex() {
	vec4 r = INSTANCE_CUSTOM;
	float a = r.x*6.28318+seed_phase;
	float period = 1.5+1.3*r.y;
	float start = seconds-r.z*0.34;
	float life = mod(max(0.0,start),period);
	float u = life/period;
	float radius = 1.0+(4.0+13.0*r.z)*(1.0-exp(-2.2*life)) + u*4.0;
	vec3 center = vec3(cos(a)*radius,0.65+2.3*r.y+u*u*(4.0+6.0*r.w),sin(a)*radius);
	float wind = 0.4*sin(life*2.0+a);
	center.xz += vec2(-sin(a),cos(a))*wind;
	float roll = a+life*(r.z-0.5);
	vec2 local = mat2(vec2(cos(roll),sin(roll)),vec2(-sin(roll),cos(roll)))*VERTEX.xy;
	vec3 offset = INV_VIEW_MATRIX[0].xyz*local.x + INV_VIEW_MATRIX[1].xyz*local.y;
	VERTEX = center + offset * (2.5+4.0*r.w+u*12.0);
	density = step(0.0,start)*(1.0-step(beam_duration,start-life))*smoothstep(0.0,0.13,u)*(1.0-smoothstep(0.42,1.0,u));
	heat = exp(-radius*0.065)*(1.0-u);
}
void fragment() {
	vec4 cloud = texture(smoke,UV);
	ALBEDO = tint_plasma(mix(vec3(0.13,0.16,0.24),vec3(0.35,0.77,1.0),heat)*cloud.rgb);
	ALPHA = cloud.a*density*0.83;
}
