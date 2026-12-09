uniform vec4 strike_color : source_color = vec4(0.15,0.55,1.0,1.0);
// Preserve neutral white, black ink and the changing brightness of the authored plasma.
vec3 tint_plasma(vec3 c) {
	float lo=min(c.r,min(c.g,c.b));
	float hi=max(c.r,max(c.g,c.b));
	return vec3(lo)+(hi-lo)*mix(strike_color.rgb,vec3(1.0),0.22*smoothstep(0.5,1.0,c.g));
}
