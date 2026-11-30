shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

instance uniform float progress : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	float radius = length(UV * 2.0 - 1.0);
	float head = mix(0.08, 0.93, progress);
	float edge = exp(-pow((radius - head) / 0.044, 2.0));
	float dust = exp(-pow((radius - head + 0.06) / 0.13, 2.0));
	ALBEDO = mix(vec3(0.64, 0.46, 0.28), vec3(1.0, 0.76, 0.49), edge);
	ALPHA = (edge * 0.43 + dust * 0.19) * (1.0 - progress);
}
