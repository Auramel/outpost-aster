shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform sampler2D turbulence : repeat_enable, filter_linear_mipmap;
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
instance uniform float age = 0.0;
instance uniform float fade : hint_range(0.0, 1.0) = 1.0;
instance uniform float variation = 0.0;
instance uniform float flame_scale = 1.0;
instance uniform float contact_fade = 0.6;
instance uniform vec3 smoke_tone = vec3(0.13, 0.105, 0.083);

void fragment() {
	vec2 centered = UV * 2.0 - 1.0;
	float radius = length(centered);
	if (radius >= 0.98) {
		discard;
	}

	vec2 seed = vec2(variation, variation * 0.71);
	vec2 rolling = centered * vec2(0.72, 0.83) + vec2(0.08, age * 0.18);
	float broad = texture(turbulence, rolling * 0.41 + seed).r;
	float curls = texture(turbulence, rolling * 0.98 - seed + vec2(broad * 0.37, age * 0.14)).r;
	float detail = texture(turbulence, rolling * 2.39 + seed + vec2(curls * 0.14, 0.0)).r;

	// Break up the silhouette with rolling lobes and keep the denser soot inside them.
	float ridge = broad * 0.63 + curls * 0.28 + detail * 0.09;
	float edge = radius + (0.51 - ridge) * 0.94;
	float silhouette = (1.0 - smoothstep(0.57, 0.87, edge)) * (1.0 - smoothstep(0.83, 0.97, radius));
	float density = smoothstep(0.17, 0.53, ridge + (1.0 - radius) * 0.11);
	float opacity = silhouette * density * fade;

	// The secondary plume and the cooling blast have no flame component.
	float flames = (1.0 - smoothstep(0.04, 0.74, age)) * flame_scale;
	vec3 fire = vec3(0.0);
	if (flames > 0.0) {
		float fire_edge = length(centered + vec2(0.0, 0.06)) + (0.57 - ridge) * 1.20;
		float core = (1.0 - smoothstep(0.15, 0.36 * flames + 0.23, fire_edge)) * flames;
		float seams = (1.0 - smoothstep(0.012, 0.11, abs(curls + broad * 0.25 - 0.63)))
			* smoothstep(0.36, 0.65, detail * 0.58 + broad * 0.42)
			* silhouette * flames * (1.0 - smoothstep(0.50, 0.92, radius));
		fire = vec3(2.15, 0.36, 0.032) * seams + vec3(5.7, 2.75, 0.47) * core;
		opacity = max(opacity, core);
	}
	if (opacity <= 0.0) {
		discard;
	}
	float shell_light = smoothstep(0.23, 0.75, broad * 0.75 + curls * 0.25 - centered.y * 0.12);
	vec3 soot = smoke_tone * mix(0.23, 1.65, shell_light);
	ALBEDO = soot + fire;

	// Intersect softly with opaque rocks and ground using linear eye-space depth.
	float depth = texture(scene_depth, SCREEN_UV).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(SCREEN_UV, depth) * 2.0 - 1.0;
#else
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth);
#endif
	vec4 behind = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	float gap = VERTEX.z - behind.z / behind.w;
	ALPHA = opacity * smoothstep(0.0, contact_fade, gap);
}
