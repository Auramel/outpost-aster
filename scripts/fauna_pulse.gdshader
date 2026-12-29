shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled;

// An additive pass on the same oriented organ, with the same folds as cuticle.py.
// Local coordinates keep the tissue attached across turns and changes of LOD.
uniform bool egg;
varying vec3 tissue;
varying float strength;

void vertex() {
	tissue = VERTEX;
	strength = egg ? 1.0 : mix(0.28, 1.0, smoothstep(0.48, 1.08, length(MODEL_MATRIX[0].xyz)));
	VERTEX += NORMAL * 0.002;
}

void fragment() {
	vec3 p = tissue;
	float h = egg ? p.y : (p.y - p.z) * 0.707107;
	float across = egg ? p.z + 0.42 * p.y * p.y : (p.y + p.z) * 0.707107;
	float fold = atan(across, p.x + 0.00001) * (egg ? 5.0 : 6.0) + h * (egg ? 1.8 : 2.14);
	float grain = sin(57.0 * h + 13.0 * p.x) * sin(66.0 * across + 22.0 * h);
	float channel = smoothstep(0.25, 0.98, -cos(fold + 0.28 * grain));
	float pulse = 0.68 + 0.32 * sin(TIME * 12.0 - h * 8.0);
	float edge = 1.0 - smoothstep(0.70, 1.0, abs(h) * (egg ? 3.2 : 2.45));
	ALBEDO = mix(vec3(0.69, 0.065, 0.012), vec3(2.6, 0.64, 0.11), channel);
	ALPHA = strength * pulse * edge * (0.18 + 0.82 * channel);
}
