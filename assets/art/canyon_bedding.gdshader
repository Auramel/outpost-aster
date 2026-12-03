shader_type spatial;
render_mode world_vertex_coords, diffuse_burley;

uniform sampler2D rock_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_roughness : filter_linear_mipmap, repeat_enable;
uniform bool cave_skin = false;

varying vec3 stone_position;
varying vec3 stone_normal;

void vertex() {
	stone_position = VERTEX;
	stone_normal = NORMAL;
}

void fragment() {
	vec3 n = normalize(stone_normal);
	vec3 weight = pow(abs(n), vec3(6.0));
	weight /= weight.x + weight.y + weight.z;
	vec3 p = stone_position;
	float dip = p.x * 0.052 + p.z * 0.038 + 0.29 * sin(p.z * 0.24 - p.x * 0.14);
	vec2 profile_x = vec2(p.z * 0.33, (p.y + dip) * 0.48);
	vec2 profile_y = vec2(p.x, p.z) * 0.32;
	vec2 profile_z = vec2(p.x * 0.33, (p.y + dip) * 0.48);
	vec3 color = texture(rock_color, profile_x).rgb * weight.x
		+ texture(rock_color, profile_y).rgb * weight.y
		+ texture(rock_color, profile_z).rgb * weight.z;

	float bed_height = p.y + dip;
	if (cave_skin) {
		bed_height += 0.21 * sin(p.x * 0.96 + p.z * 0.31) + 0.11 * sin(p.z * 1.4 - p.x * 0.70);
	}
	float band = 0.5 + 0.5 * sin(bed_height * 6.0);
	float seam = pow(0.5 + 0.5 * sin((bed_height + sin(p.z * 0.73) * 0.11) * 3.28), 5.0);
	float aggregate = 0.5 + 0.5 * sin(p.x * 0.53 + p.z * 0.23 + sin(p.y * 0.45));
	float dust = (1.0 - smoothstep(0.4, 3.1, p.y)) * (0.32 + aggregate * 0.4);
	vec3 strata_color = mix(vec3(0.78, 0.70, 0.62), vec3(1.11, 1.04, 0.96), band);
	strata_color *= 1.0 - seam * 0.24;
	if (cave_skin) {
		// Dark laminae accumulate in broken beds. Staining breaks up as
		// sediment crosses the brow and binds the roof to its pillars.
		float knot = 0.52 + 0.28 * sin(p.x * 1.12 - p.z * 0.22) + 0.15 * sin(p.z * 1.17 + p.x);
		strata_color *= mix(vec3(0.75, 0.66, 0.55), vec3(0.96, 0.91, 0.83), band) * (1.0 - seam * knot * 0.22);
		dust *= 0.35;
	}
	ALBEDO = mix(color * strata_color, color * vec3(1.25, 1.11, 0.95), dust) * COLOR.rgb;
	ROUGHNESS = 0.94;
	SPECULAR = 0.18;
	AO = 1.0 - seam * 0.19;

	vec3 view = CAMERA_POSITION_WORLD - p;
	float detail = 1.0 - smoothstep(1600.0, 7056.0, dot(view, view));
	if (detail > 0.001) {
		vec2 bump_x = texture(rock_normal, profile_x).rg - 0.5;
		vec2 bump_y = texture(rock_normal, profile_y).rg - 0.5;
		vec2 bump_z = texture(rock_normal, profile_z).rg - 0.5;
		vec3 relief = weight.x * vec3(0.0, -bump_x.y, bump_x.x)
			+ weight.y * vec3(bump_y.x, 0.0, -bump_y.y)
			+ weight.z * vec3(bump_z.x, -bump_z.y, 0.0);
		NORMAL = normalize((VIEW_MATRIX * vec4(n + relief * detail * 0.56, 0.0)).xyz);
		ROUGHNESS = mix(0.94, texture(rock_roughness, profile_x * weight.x + profile_y * weight.y + profile_z * weight.z).g, detail);
	}
}
