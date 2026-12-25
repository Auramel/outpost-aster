shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform sampler2D frame : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform float strength;

void fragment() {
	// Confine refraction to the shallow layer just above the hot valley floor.
	float z = textureLod(depth, SCREEN_UV, 0.0).r;
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, z, 1.0);
	float distance_to_surface = -view.z / view.w;
	float amount = smoothstep(25.0, 94.0, -VERTEX.z) * smoothstep(0.0, 11.0, distance_to_surface + VERTEX.z);
	vec2 at = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xz;
	float shimmer = sin(1.3 * at.x + 0.31 * at.y + TIME * 3.8) * sin(at.y * .57 - TIME * 2.9);
	vec2 offset = vec2(0.16, 1.0) * shimmer * 0.00115 * amount * strength;
	ALBEDO = textureLod(frame, SCREEN_UV + offset, 0.0).rgb;
	ALPHA = amount * strength;
}
