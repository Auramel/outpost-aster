shader_type spatial;
render_mode depth_draw_never, cull_back, specular_disabled;

uniform float load_fraction = 0.0;
uniform vec3 upwind;
uniform bool architecture = false;
uniform sampler2D roof : filter_linear, repeat_disable;
uniform vec4 bounds;
uniform float grit_scale = 1.0;
varying vec3 local;
varying vec3 at;
varying vec3 outside;

void vertex() {
	local = VERTEX;
	at = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
	outside = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

float grain(vec3 p) {
	p = fract(p * vec3(.1031, .1030, .0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

void fragment() {
	vec3 n = normalize(outside);
	float exposure = load_fraction * (1. - smoothstep(32., 56., distance(at, CAMERA_POSITION_WORLD)));
	if (architecture) {
		vec2 chart = (at.xz - bounds.xy) / bounds.zw;
		float top = texture(roof, chart).r;
		float ridge = texture(roof, chart + upwind.xz * 2.4 / bounds.zw).r;
		exposure *= smoothstep(top - 1.05, top - .08, at.y);
		exposure *= mix(.18, 1., smoothstep(ridge - 2.4, ridge - .32, at.y));
	}
	float settle = smoothstep(-.05, .86, n.y);
	float catchment = mix(.04, .42, max(0., dot(n, upwind))) * smoothstep(-.65, 0., n.y);
	float mask = exposure * max(settle, catchment);
	if (mask < .008) { discard; }
	vec3 p = local * grit_scale;
	vec2 uv = (p.xz + p.y * vec2(.43, .81)) * vec2(3.2, 9.5);
	vec2 cell = floor(uv);
	vec2 weight = smoothstep(vec2(0.), vec2(1.), fract(uv));
	float streak = mix(mix(grain(vec3(cell, 0.)), grain(vec3(cell + vec2(1., 0.), 0.)), weight.x),
		mix(grain(vec3(cell + vec2(0., 1.), 0.)), grain(vec3(cell + vec2(1.), 0.)), weight.x), weight.y);
	float grit = grain(floor(p * 480.));
	float detail = mix(.5, grit, 1. - smoothstep(.7, 2.2, length(fwidth(p)) * 480.));
	float density = mask * (.59 + .20 * streak + .21 * detail);
	ALBEDO = mix(vec3(.26, .136, .068), vec3(.49, .332, .183), .68 * detail + .32 * streak);
	ROUGHNESS = .94;
	ALPHA = density * .87;
}
