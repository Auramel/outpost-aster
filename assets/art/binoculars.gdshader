shader_type canvas_item;
render_mode unshaded;

void fragment() {
	vec2 lens = UV - 0.5;
	lens.x *= SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	lens.x = abs(lens.x) - 0.17;

	float radius = length(lens);
	float edge = fwidth(radius);
	float opening = smoothstep(0.369 - edge, 0.369 + edge, radius);
	float rim = smoothstep(0.346, 0.363, radius) * (1.0 - smoothstep(0.370, 0.395, radius));
	float glass = smoothstep(0.25, 0.364, radius);
	vec3 tint = mix(vec3(0.055, 0.12, 0.13), vec3(0.008, 0.013, 0.018), opening);
	tint += rim * vec3(0.042, 0.062, 0.073);
	COLOR = vec4(tint, mix(0.025 + glass * 0.24, 0.99, opening));
}
