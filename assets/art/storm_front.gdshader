shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;

uniform sampler2D billows : repeat_enable, filter_linear_mipmap;
uniform float strength;
uniform float light;

void fragment() {
	vec2 at = UV * vec2(5.5, 0.82);
	vec2 curl = texture(billows, at * 1.8 + vec2(TIME * 0.012, 0.0)).rg;
	float body = texture(billows, at + curl * 0.16 + vec2(0.0, TIME * 0.023)).r;
	float grit = texture(billows, at * 4.7 - vec2(TIME * 0.017, -TIME * 0.054)).r;
	float depth = smoothstep(0.24, 0.56, UV.y + (body - 0.5) * 0.65 + (grit - 0.5) * 0.13);
	vec3 dust = mix(vec3(0.003, 0.004, 0.007), vec3(0.44, 0.236, 0.106), light);
	ALBEDO = dust * (0.32 + 0.6 * body + 0.25 * grit + 0.5 * (1.0 - depth));
	ALPHA = depth * strength * smoothstep(1.0, 13.0, -VERTEX.z);
}
