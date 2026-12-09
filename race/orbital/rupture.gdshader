shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, fog_disabled;
#include "res://race/orbital/palette.gdshaderinc"
uniform float seconds;
uniform float beam_duration;
uniform float seed_phase;

float ring(float r, float radius, float width) {
	return exp(-abs(r-radius)/width);
}
void fragment() {
	vec2 p = (UV-0.5)*94.0;
	float r = length(p);
	float a = atan(p.y,p.x) + seed_phase;
	float t = seconds;
	float lock = smoothstep(-2.2,-0.18,t);
	float reticle = (ring(r,mix(19.0,8.5,lock),0.18)*(0.45+0.55*smoothstep(-0.6,0.4,cos(a*9.0+t*1.6)))
		+ ring(r,8.5,0.085) + ring(r,11.0,0.43)*pow(max(0.0,cos(a*28.0)),16.0))
		* smoothstep(-2.2,-1.8,t)*(1.0-smoothstep(-0.04,0.24,t));
	float live = smoothstep(-0.03,0.07,t)*(1.0-smoothstep(beam_duration,beam_duration+0.65,t));
	float arrival = smoothstep(0.0,1.0,max(t,0.0)*52.0-r);
	float branch = a*6.0 + 0.40*sin(r*0.51+a*3.0) + 0.21*sin(r*1.18-a*5.0);
	float split = abs(sin(branch+sin(r*0.35+0.6)*0.65));
	float cracks = exp(-abs(sin(branch))*(7.0+r*0.65)) + 0.65*exp(-split*(13.0+r))*smoothstep(4.0,9.0,r);
	float jagged_end = 23.0+5.0*sin(a*7.0)+2.0*cos(a*19.0);
	cracks *= arrival*(1.0-smoothstep(jagged_end-5.0,jagged_end,r))*(0.72+0.28*sin(r*1.3-t*6.0));
	float wash = exp(-r*0.17)*live;
	float front = ring(r,max(0.0,t)*41.0,0.65)*smoothstep(-0.01,0.06,t)*(1.0-smoothstep(0.63,1.05,t));
	float inner = ring(r,mod(max(t,0.0)*13.0,16.0),0.34)*(1.0-smoothstep(8.0,16.0,r))*live*0.4;
	float cooling = 1.0-smoothstep(beam_duration,beam_duration+2.75,t);
	float soot = (1.0-smoothstep(3.5,jagged_end,r))*arrival*cooling*0.5;
	float glow = cracks*cooling+front+inner+wash+reticle;
	ALBEDO = tint_plasma(mix(vec3(0.026,0.044,0.072),mix(vec3(0.07,0.48,1.0),vec3(0.84,1.0,1.0),clamp(glow*0.78,0.0,1.0)),clamp(glow*2.5,0.0,1.0)));
	ALPHA = clamp(soot+glow,0.0,1.0);
}
