shader_type spatial;
render_mode cull_back;
uniform sampler2D asphalt : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
varying vec3 ground;
varying float slope;
void vertex() {
	ground=VERTEX;
	slope=1.0-NORMAL.y;
}
void fragment() {
	vec2 p=ground.xz;
	float road=min(abs(p.x),abs(p.y));
	float along=max(abs(p.x),abs(p.y));
	float apron=length(p);
	float grain=texture(sand,p*0.018).r;
	float edge=min(road-7.5,apron-26.0)+(grain-0.45)*2.8;
	vec2 slabs=p*0.15;
	vec2 coord=vec2(0.16+0.68*abs(fract(slabs.x*.5)*2.-1.),slabs.y);
	vec3 tar=textureGrad(asphalt,coord,dFdx(slabs)*vec2(.68,1.),dFdy(slabs)*vec2(.68,1.)).rgb;
	vec3 soil=texture(sand,p*0.095).rgb;
	float grit=dot(soil,vec3(.30,.58,.12));
	vec3 stone=mix(vec3(.34,.32,.29),vec3(.59,.53,.45),grain);
	float strata=.97+.03*sin(ground.y*.53+grain*3.);
	soil=mix(vec3(.70,.65,.55)*grit,soil*.79,.35);
	soil=mix(soil,stone*strata*(.83+.28*grit),smoothstep(.06,.32,slope));
	vec3 col=mix(tar*.76,soil,smoothstep(-1.0,1.3,edge));
	float aa=max(0.035,fwidth(road));
	float shoulders=1.-smoothstep(.055,.055+aa,abs(road-6.9));
	float center=(1.-smoothstep(.085,.085+aa,road))*step(0.48,fract(along/8.));
	col=mix(col,vec3(.64,.42,.13),(shoulders+center)*smoothstep(24.,28.,apron)*.76);
	float ring=1.-smoothstep(.85,1.05,abs(apron-7.6));
	float hatch=step(.49,fract(atan(p.y,p.x)*12.73));
	col=mix(col,mix(vec3(.055),vec3(.7,.44,.085),hatch),ring*.85);
	ALBEDO=col;
	ROUGHNESS=.96;
}
