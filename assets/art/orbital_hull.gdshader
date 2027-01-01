shader_type spatial;
render_mode fog_disabled, shadows_disabled;

// Bounce from the sunlit canyon reaches the otherwise unlit belly. Apply it
// to the actual plate and its livery rather than adding a flat white glow.
uniform sampler2D plates : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grain : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 tint : source_color = vec3(1.);
uniform float metal;
uniform float rough;
uniform float relief;
uniform vec3 bounce;
varying float reflected;

void vertex() {
	vec3 axis = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	reflected = 0.26 + 0.74 * max(dot(axis, vec3(-0.74, -0.61, -0.28)), 0.0);
}

void fragment() {
	vec3 armor = tint * COLOR.rgb * texture(plates, UV).rgb;
	ALBEDO = armor;
	ROUGHNESS = rough * texture(grain, UV).r;
	METALLIC = metal;
	NORMAL_MAP = texture(detail, UV).rgb;
	NORMAL_MAP_DEPTH = relief;
	EMISSION = armor * bounce * reflected;
}
