shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back;

uniform vec3 beam_tint : source_color = vec3(.57, .77, 1.0);
uniform float beam_length = 38.0;
varying float height_on_beam;

void vertex() {
	height_on_beam = VERTEX.y / beam_length + 0.5;
}

void fragment() {
	float side_fade = smoothstep(0.02, 0.84, abs(dot(normalize(NORMAL), VIEW)));
	float length_fade = (1.0 - smoothstep(0.14, 1.0, height_on_beam)) * smoothstep(0.0, 0.05, height_on_beam);
	ALBEDO = beam_tint;
	ALPHA = side_fade * length_fade * 0.115;
}
