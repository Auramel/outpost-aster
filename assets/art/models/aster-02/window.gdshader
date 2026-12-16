shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

void fragment() {
	vec2 rim = abs(2.0 * UV - 1.0);
	float edge = pow(max(rim.x, rim.y), 5.0);
	ALBEDO = vec3(0.11, 0.36, 0.59);
	ALPHA = 0.003 + edge * 0.105;
}
