shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform sampler2D turbulence : repeat_enable, filter_linear_mipmap;
instance uniform float progress : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 centered = UV * 2.0 - 1.0;
	float breakup = texture(turbulence, centered * 1.18 + vec2(progress * 0.25, 0.03)).r;
	float radius = length(centered) + (breakup - 0.5) * 0.12;
	float head = mix(0.10, 0.94, progress);
	float edge = abs(radius - head);
	float rim = 1.0 - smoothstep(0.005, 0.063, edge);
	float tail = (1.0 - smoothstep(0.045, 0.26, head - radius)) * (1.0 - smoothstep(head - 0.03, head + 0.04, radius));
	float decay = (1.0 - progress) * smoothstep(0.19, 0.67, breakup);
	ALBEDO = mix(vec3(0.29, 0.18, 0.105), vec3(0.62, 0.43, 0.25), rim);
	ALPHA = (rim * 0.25 + tail * 0.27) * decay;
}
