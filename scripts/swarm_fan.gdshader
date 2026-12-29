shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

// The stormcaller membrane has its own translucent, emissive material.
uniform sampler2D paint : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D detail : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D finish : filter_linear_mipmap, repeat_enable;
uniform sampler2D veins : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color;
uniform vec4 glow_tint : source_color;
uniform float metal;
uniform float gloss;
uniform float rough;
uniform bool thermal;

void fragment() {
	if (FRONT_FACING == (COLOR.r > 0.5)) {
		NORMAL = -NORMAL;
		TANGENT = -TANGENT;
		BINORMAL = -BINORMAL;
	}
	if (thermal && COLOR.g > 0.5) {
		float facing = abs(dot(NORMAL, VIEW));
		ALBEDO = vec3(0.0);
		SPECULAR = 0.0;
		EMISSION = vec3(1.0, 0.035 + 0.48 * facing * facing, 1.0);
		ALPHA = 1.0;
	} else {
		vec4 color = texture(paint, UV) * tint;
		ALBEDO = color.rgb;
		ALPHA = color.a;
		vec3 orm = texture(finish, UV).rgb;
		ROUGHNESS = orm.g * rough;
		METALLIC = orm.b * metal;
		SPECULAR = gloss;
		NORMAL_MAP = texture(detail, UV).rgb;
		EMISSION = texture(veins, UV).rgb * glow_tint.rgb;
	}
}
