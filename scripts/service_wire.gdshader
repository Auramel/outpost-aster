shader_type spatial;
render_mode cull_disabled;
uniform float phase;
uniform float bend;
uniform vec3 downwind;

void vertex() {
	// UV.x encodes flex, exactly zero at anchors. UV.y separates resonances.
	float swing = sin(phase * 5.3 + UV.y) * .28 + sin(phase * 9.4 + UV.y) * .11;
	VERTEX += UV.x * bend * (downwind * (.67 + swing) + vec3(0., swing * .21, 0.));
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = mix(.79, .37, COLOR.a);
	METALLIC = COLOR.a * .72;
}
