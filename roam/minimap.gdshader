shader_type canvas_item;
uniform vec2 center_uv;
uniform float angle;
uniform float span = 0.1358;
uniform sampler2D mask_image : filter_linear, repeat_disable;
uniform bool overview = false;
void fragment() {
	vec2 p = UV - 0.5;
	mat2 rotation = mat2(vec2(cos(angle),sin(angle)),vec2(-sin(angle),cos(angle)));
	vec2 tex = overview ? UV : center_uv + rotation * p * span;
	vec4 map = texture(TEXTURE, clamp(tex,vec2(0.001),vec2(0.999)));
	// The original 512 m border sits inside a 520 m orthographic viewport.
	vec2 mask_uv = p * (520.0/512.0) + 0.5;
	float opacity = overview ? 1.0 : texture(mask_image, mask_uv).a;
	if (!overview && (opacity < 0.01)) discard;
	COLOR = vec4(map.rgb, opacity);
}
