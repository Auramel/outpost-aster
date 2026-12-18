shader_type spatial;
render_mode unshaded, cull_disabled;

// Encode heat on the visible surface only. Keep the normal depth test.
void fragment() {
	float facing = abs(dot(NORMAL, VIEW));
	ALBEDO = vec3(1.0, 0.035 + 0.48 * facing * facing, 1.0);
}
