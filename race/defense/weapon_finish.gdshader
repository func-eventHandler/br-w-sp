shader_type spatial;
uniform sampler2D atlas : source_color, filter_linear_mipmap;
uniform vec4 accent : source_color = vec4(1.0);
uniform bool grey = false;
void fragment() {
	vec3 base = texture(atlas, UV).rgb;
	float luma = dot(base, vec3(0.299,0.587,0.114));
	float warm = smoothstep(0.025,0.32,base.r-max(base.b,base.g*0.72));
	ALBEDO = grey ? vec3(luma) : mix(base,accent.rgb * max(luma,base.r),warm);
	EMISSION = grey ? vec3(0.0) : accent.rgb*warm*0.18;
	ROUGHNESS = 0.52;
}
