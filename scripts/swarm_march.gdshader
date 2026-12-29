shader_type spatial;
render_mode cull_disabled;

uniform sampler2D poses : filter_nearest, repeat_disable;
uniform int part;
uniform int parts;
uniform int mask;
uniform bool mirrored;
uniform bool thermal;
uniform sampler2D paint : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D detail : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D finish : filter_linear_mipmap, repeat_enable;
uniform sampler2D occlusion : filter_linear_mipmap, repeat_enable;
uniform float metal;
uniform float gloss;
uniform float rough;

varying flat float falling;

// Use the same two samples as the ray query, including the last frame.
// Hardware filtering of float textures can round the fractional phase.
vec4 pose_row(int row, int frame, float t) {
	return mix(texelFetch(poses, ivec2(frame, row), 0), texelFetch(poses, ivec2(frame + 1, row), 0), t);
}

void vertex() {
	int track = int(INSTANCE_CUSTOM.y);
	falling = track == 1 ? 1.0 : 0.0;
	if ((int(INSTANCE_CUSTOM.z) & mask) != 0) {
		VERTEX = vec3(0.0);
	} else {
		int last = textureSize(poses, 0).x - 1;
		float phase = INSTANCE_CUSTOM.x * float(last);
		int frame = min(int(phase), last - 1);
		float t = phase - float(frame);
		int row = (track * parts + part) * 3;
		vec4 x = pose_row(row, frame, t);
		vec4 y = pose_row(row + 1, frame, t);
		vec4 z = pose_row(row + 2, frame, t);
		mat3 axes = transpose(mat3(x.xyz, y.xyz, z.xyz));
		VERTEX = axes * VERTEX + vec3(x.w, y.w, z.w);
		NORMAL = normalize(axes * NORMAL);
		TANGENT = normalize(axes * TANGENT);
		BINORMAL = normalize(axes * BINORMAL);
	}
}

void fragment() {
	if (FRONT_FACING == mirrored) {
		NORMAL = -NORMAL;
		TANGENT = -TANGENT;
		BINORMAL = -BINORMAL;
	}
	if (thermal && falling == 0.0) {
		// thermal_target.gdshader encodes living heat without lighting.
		float facing = abs(dot(NORMAL, VIEW));
		ALBEDO = vec3(0.0);
		SPECULAR = 0.0;
		EMISSION = vec3(1.0, 0.035 + 0.48 * facing * facing, 1.0);
	} else {
		ALBEDO = texture(paint, UV).rgb;
		vec3 orm = texture(finish, UV).rgb;
		ROUGHNESS = orm.g * rough;
		METALLIC = orm.b * metal;
		SPECULAR = gloss;
		AO = texture(occlusion, UV).r;
		NORMAL_MAP = texture(detail, UV).rgb;
	}
}
