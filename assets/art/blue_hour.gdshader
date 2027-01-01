shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D scene : hint_screen_texture, repeat_disable, filter_linear;
uniform float moon = 0.0;

varying float grain_frame;

void vertex() {
	grain_frame = mod(floor(TIME * 24.0), 256.0);
}

// Four bilinear reads form a symmetric three-pixel kernel. Work in final
// device pixels, independent of the 3D resolution, before drawing the HUD.
void fragment() {
	vec2 step_uv = SCREEN_PIXEL_SIZE * 0.27;
	vec3 rgb = 0.25 * (
		textureLod(scene, SCREEN_UV + step_uv, 0.0).rgb +
		textureLod(scene, SCREEN_UV - step_uv, 0.0).rgb +
		textureLod(scene, SCREEN_UV + vec2(step_uv.x, -step_uv.y), 0.0).rgb +
		textureLod(scene, SCREEN_UV + vec2(-step_uv.x, step_uv.y), 0.0).rgb);

	float light = dot(rgb, vec3(0.2126, 0.7152, 0.0722));
	if (moon > 0.0) {
		// Keep amber lamps, muzzle flashes and hive embers distinct.
		float warm = smoothstep(0.018, 0.14, rgb.r - rgb.g) * smoothstep(0.26, 0.52, rgb.r);
		vec3 silver = light * vec3(0.50, 0.99, 1.32);
		vec3 graded = mix(silver, rgb * vec3(0.57, 0.98, 1.09), 0.60);
		graded *= mix(0.86, 1.07, smoothstep(0.15, 0.52, light));
		float highlights = smoothstep(0.48, 0.86, light);
		rgb = mix(rgb, graded, moon * (1.0 - warm) * (1.0 - highlights));
	}

	// Monochrome emulsion at 24 Hz, tapering to zero at black and white.
	vec3 p = fract(vec3(FRAGCOORD.xy, grain_frame) * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yzx + 33.33);
	float grain = fract((p.x + p.y) * p.z) - 0.5;
	float density = smoothstep(0.0, 0.17, light) * (1.0 - smoothstep(0.55, 1.0, light));
	COLOR = vec4(rgb + grain * density * 0.016, 1.0);
}
