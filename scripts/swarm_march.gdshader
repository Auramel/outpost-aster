shader_type spatial;
render_mode cull_disabled;

uniform sampler2D poses : filter_linear, repeat_disable;
uniform int part;
uniform bool mirrored;
uniform sampler2D paint : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D detail : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D finish : filter_linear_mipmap, repeat_enable;
uniform sampler2D occlusion : filter_linear_mipmap, repeat_enable;
uniform float metal;
uniform float gloss;
uniform float rough;

void vertex() {
	// The last sample duplicates frame zero. Filter within one track only.
	vec2 size = vec2(textureSize(poses, 0));
	float u = (INSTANCE_CUSTOM.x * (size.x - 1.0) + 0.5) / size.x;
	float v = float(part * 3) + 0.5 + INSTANCE_CUSTOM.y * size.y * 0.5;
	vec4 x = textureLod(poses, vec2(u, v / size.y), 0.0);
	vec4 y = textureLod(poses, vec2(u, (v + 1.0) / size.y), 0.0);
	vec4 z = textureLod(poses, vec2(u, (v + 2.0) / size.y), 0.0);
	mat3 axes = transpose(mat3(x.xyz, y.xyz, z.xyz));
	VERTEX = axes * VERTEX + vec3(x.w, y.w, z.w);
	NORMAL = normalize(axes * NORMAL);
	TANGENT = normalize(axes * TANGENT);
	BINORMAL = normalize(axes * BINORMAL);
}

void fragment() {
	if (FRONT_FACING == mirrored) {
		NORMAL = -NORMAL;
		TANGENT = -TANGENT;
		BINORMAL = -BINORMAL;
	}
	ALBEDO = texture(paint, UV).rgb;
	vec3 orm = texture(finish, UV).rgb;
	ROUGHNESS = orm.g * rough;
	METALLIC = orm.b * metal;
	SPECULAR = gloss;
	AO = texture(occlusion, UV).r;
	NORMAL_MAP = texture(detail, UV).rgb;
}
