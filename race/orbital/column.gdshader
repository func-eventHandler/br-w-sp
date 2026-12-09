shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, fog_disabled;
#include "res://race/orbital/palette.gdshaderinc"
uniform float seconds;
uniform float beam_duration;
uniform float seed_phase;

uniform vec3 upper_offset;
uniform float width_multiplier;
void vertex() {
	vec3 axis = normalize(upper_offset);
	vec3 eye = normalize(CAMERA_POSITION_WORLD-MODEL_MATRIX[3].xyz);
	vec3 side = cross(axis,eye);
	if(length(side)<0.001) side=cross(axis,vec3(1.0,0.0,0.0));
	VERTEX = upper_offset*(1.0-UV.y)+normalize(side)*VERTEX.x*width_multiplier;
}

void fragment() {
	float x = (UV.x - 0.5) * 44.0;
	float h = (1.0 - UV.y) * 420.0;
	float t = seconds;
	float live = smoothstep(0.11, 0.24, t) * (1.0 - smoothstep(beam_duration, beam_duration + 0.36, t));
	float charge = smoothstep(-2.2, -0.02, t);
	float width = 3.6 + 0.26*sin(t*13.0-h*0.18) + 0.13*sin(h*0.43+t*17.0);
	float d = abs(x);
	float core = exp(-pow(d/width, 2.0)*1.5);
	float mantle = exp(-d*0.34);
	float root = exp(-h*0.155);
	float lines = 0.0;
	for (int i=0; i<4; i++) {
		float k = float(i)*1.571 + seed_phase;
		float helix = sin(h*0.17 + t*5.2 + k) * (3.4 + root*7.0)
			+ sin(h*0.73 - t*11.0 + k)*0.54 + sin(h*1.71+t*15.0+k)*0.24;
		lines += exp(-abs(x-helix)*3.7);
	}
	float flow = 0.73 + 0.27*sin(h*0.55+t*23.0+sin(x*0.9+h*0.08));
	float pilot = charge * (1.0-live) * (1.0-smoothstep(0.0,0.2,t)) * exp(-d*5.0);
	float corona = exp(-d/(2.6+root*8.0))*root;
	vec3 light = vec3(0.85,0.98,1.0)*(core*1.9 + pilot)
		+ vec3(0.03,0.34,1.0)*(mantle*flow + corona)*1.55
		+ vec3(0.19,0.72,1.0)*lines*0.88;
	float extinction = (1.0-smoothstep(370.0,420.0,h));
	// A dark channel opens between the blue plasma walls after ignition.
	float wall = exp(-pow((d - (width + 1.4))/2.7,2.0));
	float seam = sin(h*0.39+t*10.0)*0.38 + sin(h*0.77-t*7.3+seed_phase)*0.27;
	float hollow = (1.0-smoothstep(width-1.6,width+1.05,d+seam))*smoothstep(0.21,0.53,t);
	float surge = pow(max(0.0,cos(t*3.05 + 0.22*sin(t*2.4))),12.0);
	float ripple = 0.86+0.14*sin(h*0.83+t*11.0+sin(x*1.4-h*0.7));
	vec3 sheath = vec3(0.08,0.47,1.0)*(wall+mantle)*1.2*ripple + vec3(0.3,0.87,1.0)*lines*0.49;
	ALBEDO = tint_plasma(mix(light+sheath, mix(vec3(0.012,0.021,0.047),vec3(0.65,0.98,1.0),surge),hollow));
	float coverage = max(max(wall*0.9,hollow),clamp(core+mantle+corona+lines*0.64,0.0,1.0));
	ALPHA = clamp((live*coverage+pilot)*extinction,0.0,1.0);
}
