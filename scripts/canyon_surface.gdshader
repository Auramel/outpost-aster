shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Both maps are used as reflectance and as filtered relief. Read the
// unconverted channel values for the height signal and retain the linear
// vertex colours of the original valley for the large iron and salt bands.
uniform sampler2D deposit : repeat_enable, filter_linear_mipmap;
uniform bool bedrock = false;
uniform float span = 3.2;
varying vec3 site;
varying vec3 slope;

void vertex() {
	site = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	slope = MODEL_NORMAL_MATRIX * NORMAL;
}

// Fold inside the source border. Gradients come from the unfurled plane,
// so the mip level remains continuous through a fold.
vec3 relief(vec2 q) {
	vec2 uv = abs(fract(q * 0.5) * 2.0 - 1.0) * 0.996 + 0.002;
	return textureGrad(deposit, uv, dFdx(q), dFdy(q)).rgb;
}

void fragment() {
	vec3 n = normalize(slope);
	vec2 p = site.xz;
	vec2 wind = vec2(dot(p, vec2(0.91, -0.415)), dot(p, vec2(0.415, 0.91)));
	// Two levels of independent low frequency drift, fixed to the valley.
	vec2 swell = relief(wind * vec2(0.011, 0.029) + 0.32).rg;
	vec3 tint = COLOR.rgb;
	float height;
	if (bedrock) {
		vec3 weight = n * n;
		weight *= weight;
		weight /= dot(weight, vec3(1.0));
		vec3 q = site / span;
		float bed = -q.y + dot(q.xz, vec2(0.041, 0.018)) + 0.091 * sin(dot(q.xz, vec2(1.16, 0.75)));
		vec3 chip = relief(vec2(q.z + q.x * 0.13, bed)) * weight.x
			+ relief(vec2(q.x - q.z * 0.21, bed + 0.27)) * weight.z
			+ relief(wind / span) * weight.y;
		vec3 face = relief(vec2(wind.x / span * 0.37 + q.y * 0.06, bed * 0.47));
		float seam = dot(chip, vec3(0.55,0.35,0.10)) - 0.485;
		float fault = (face.r - 0.66) * (1.0 - 0.86 * weight.y);
		float dust = smoothstep(0.51, 0.99, n.y) * smoothstep(0.28, 0.71, swell.r);
		tint = mix(tint * vec3(0.87,0.80,0.79), vec3(0.48,0.293,0.159), dust * 0.57);
		tint *= clamp(0.95 + seam * 3.1 + fault * 1.23, 0.17, 1.75);
		tint *= vec3(1.0, 0.95 + 0.12 * swell.g, 0.88 + 0.25 * swell.g);
		height = (seam * 0.027 + fault * 0.029) * span;
	} else {
		vec2 trail = vec2(dot(p, vec2(0.73, 0.68)), dot(p, vec2(-0.68, 0.73)));
		vec3 sand = relief(wind / span);
		vec3 gravel = relief(trail / (span * 2.73) + 0.6);
		float rough = smoothstep(0.59, 0.74, swell.g + (gravel.g - 0.64) * 0.42);
		float pebble = mix(sand.g, gravel.g, rough * 0.64) - 0.645;
		float line = wind.y * 22.0 + 1.25 * sin(wind.x * 2.3 + wind.y) + 4.1 * sin(wind.x * 0.8 - wind.y * 1.9);
		float ripple = (sin(line) - 0.26 * sin(2.0 * line)) * (1.0 - rough) * (1.0 - smoothstep(0.4, 2.4, fwidth(line)));
		tint = mix(tint, vec3(0.46, 0.235, 0.102), 0.21);
		tint *= vec3(0.89, 0.835, 0.77) * clamp(0.92 + pebble * 2.25 + (swell.g - 0.64) * 0.9 + ripple * 0.065, 0.18, 1.62);
		height = pebble * 0.028 + ripple * 0.0045;
	}
	// Project the screen-space height differential into the actual
	// tangent plane. The imported meshes have no UVs or tangents.
	vec3 dx = dFdx(VERTEX);
	vec3 dy = dFdy(VERTEX);
	vec3 x = cross(dy, NORMAL);
	vec3 y = cross(NORMAL, dx);
	float det = dot(dx, x);
	vec3 grad = (x * dFdx(height) + y * dFdy(height)) * sign(det) / max(abs(det), 1e-10);
	NORMAL = normalize(NORMAL - grad * inversesqrt(1.0 + dot(grad, grad) * 1.35));
	ALBEDO = tint;
	ROUGHNESS = bedrock ? 0.85 : 0.94;
	SPECULAR = 0.25;
}
