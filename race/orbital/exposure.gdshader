shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, fog_disabled, shadows_disabled, blend_mix;
uniform float darkness;
uniform float silhouette;
uniform float whiteout;
void vertex() {
	POSITION=vec4(VERTEX.xy,0.0,1.0);
}
void fragment() {
	// Draw the environment exposure before the plasma. Depth is retained for occlusion.
	float dim=max(darkness*0.92,silhouette*0.985);
	float cover=whiteout+dim*(1.0-whiteout);
	ALBEDO=mix(vec3(0.008,0.016,0.032),vec3(0.86,0.95,1.0),whiteout/max(cover,0.0001));
	ALPHA=cover;
}
