shader_type spatial;

uniform vec2 span;
uniform bool longitudinal;
uniform bool belt;
uniform vec3 paint : source_color;
varying float height;

void vertex() {
	height = ((longitudinal ? VERTEX.x : VERTEX.y) - span.x) / max(span.y, 0.0001);
	VERTEX += NORMAL * 0.00014;
}

void fragment() {
	bool band = abs(height - 0.32) < 0.061 || abs(height - 0.43) < 0.017;
	if (!band && !(belt && abs(height - 0.80) < 0.021)) {
		discard;
	}
	ALBEDO = paint;
	ROUGHNESS = 0.63;
}
