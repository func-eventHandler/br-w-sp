shader_type spatial;

uniform sampler2D street_atlas : source_color, filter_linear_mipmap;
varying vec2 floor_pos;

void vertex() {
	floor_pos = VERTEX.xz;
}

void fragment() {
	// Concrete occupies the bottom-left quadrant of the original City street atlas.
	vec2 tile = fract(floor_pos / vec2(5.4, 4.8));
	vec2 uv = vec2(0.004, 0.506) + tile * vec2(0.465, 0.488);
	ALBEDO = textureGrad(street_atlas, uv, dFdx(floor_pos / vec2(5.4,4.8)) * vec2(0.465,0.488), dFdy(floor_pos / vec2(5.4,4.8)) * vec2(0.465,0.488)).rgb * vec3(0.73, 0.76, 0.78);
	ROUGHNESS = 0.91;
}
