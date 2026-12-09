shader_type spatial;
uniform bool chamber=false;
uniform vec4 enamel : source_color=vec4(.19,.27,.3,1.);
uniform float integrity=1.0;
void fragment() {
	vec2 panels=UV*vec2(16.0,3.0);
	vec2 edge=min(fract(panels),1.0-fract(panels));
	float seam=smoothstep(.011,.045,min(edge.x,edge.y));
	float stud=1.-smoothstep(.028,.052,length(edge-vec2(.09,.13)));
	vec3 alloy=mix(enamel.rgb*.4,enamel.rgb,seam)+vec3(stud*.16);
	float fins=smoothstep(.14,.28,abs(fract(UV.y*26.)-.5));
	if (chamber) {
		vec3 plasma=mix(vec3(1.,.12,.025),vec3(.06,.68,.85),smoothstep(.12,.7,integrity));
		float flow=.73+.22*sin(UV.y*32.-TIME*3.0+UV.x*6.28);
		float grille=fins*smoothstep(.04,.11,edge.x);
		ALBEDO=mix(vec3(.045,.065,.07),plasma*.65,grille);
		EMISSION=plasma*flow*grille;
	} else {ALBEDO=alloy;}
	METALLIC=chamber ? .24 : .54;
	ROUGHNESS=chamber ? .33 : .56;
}
