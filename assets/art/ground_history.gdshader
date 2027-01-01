shader_type spatial;
render_mode depth_draw_never, blend_mix, shadows_disabled, specular_disabled;
uniform sampler2D history : filter_linear, repeat_disable;
uniform vec2 start;
uniform vec2 uv_scale;
uniform float wind;
uniform float sand;
varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 xz = world.xz;
	vec2 at = (xz - start) * uv_scale;
	if (at.y < 0.033 || any(lessThan(at, vec2(0.0))) || any(greaterThan(at, vec2(1.0)))) {
		discard;
	}
	vec4 stain = texture(history, at);
	if (sand == 0.0 && wind == 0.0 && all(equal(stain.rgb, vec3(0.0)))) {
		discard;
	}
	vec3 cell = fract(floor(xz.xyx * 16.0) * vec3(0.1031, 0.1030, 0.0973));
	cell += dot(cell, cell.yzx + 33.33);
	float grit = mix(fract((cell.x + cell.y) * cell.z), 0.5, smoothstep(8.0, 58.0, -VERTEX.z));
	float ripples = sin(dot(xz, vec2(1.15, 5.6)) + 0.65 * sin(xz.x * 2.1));
	float slip = wind * smoothstep(.52, 1.0, sin(xz.x * 1.9 + xz.y * 0.13 - TIME * 9.0) * ripples);
	float sand_cover = sand * (0.32 + 0.13 * ripples + 0.16 * grit) + 0.29 * slip;
	float damage = max(stain.r, stain.g) * (0.62 + 0.38 * grit);
	vec3 burn = mix(vec3(0.036, 0.018, 0.012), vec3(0.32, 0.15, 0.07), stain.b);
	vec3 dirt = mix(burn, vec3(0.126, 0.018, 0.005), stain.r);
	float fresh = max(0.0, sand_cover - stain.a * 0.55);
	float cover = mix(sand_cover, fresh, damage);
	ALBEDO = mix(dirt, vec3(0.68, 0.39, 0.17), cover / max(.001, cover + damage));
	ALPHA = clamp(damage + stain.b * .46 + cover, 0.0, .92);
	ROUGHNESS = 0.94;
}
