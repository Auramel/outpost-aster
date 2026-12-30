uniform sampler2D paint : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D detail : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D finish : filter_linear_mipmap, repeat_enable;
uniform sampler2D occlusion : filter_linear_mipmap, repeat_enable;
uniform bool packed_ao;
uniform float metal;
uniform float gloss;
uniform float rough;

void fragment() {
#ifdef TWO_SIDED
	if (FRONT_FACING == (COLOR.r > 0.5)) {
		NORMAL = -NORMAL;
		TANGENT = -TANGENT;
		BINORMAL = -BINORMAL;
	}
#endif
#ifdef THERMAL
	if (COLOR.g > 0.5) {
		// thermal_target.gdshader encodes living heat without lighting.
		float facing = abs(dot(NORMAL, VIEW));
		ALBEDO = vec3(0.0);
		SPECULAR = 0.0;
		EMISSION = vec3(1.0, 0.035 + 0.48 * facing * facing, 1.0);
	} else
#endif
	{
		ALBEDO = texture(paint, UV).rgb;
		vec3 orm = texture(finish, UV).rgb;
		ROUGHNESS = orm.g * rough;
		METALLIC = orm.b * metal;
		SPECULAR = gloss;
		// If both slots reference the identical ORM map, share the tap.
		AO = packed_ao ? orm.r : texture(occlusion, UV).r;
		NORMAL_MAP = texture(detail, UV).rgb;
	}
}
