shader_type spatial;
render_mode world_vertex_coords, diffuse_burley;

uniform sampler2D basin_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D basin_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D basin_roughness : filter_linear_mipmap, repeat_enable;
uniform sampler2D grit_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grit_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grit_surface : filter_linear_mipmap, repeat_enable;
uniform sampler2D stone_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D stone_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D stone_surface : filter_linear_mipmap, repeat_enable;
uniform vec3 basin_tint : source_color = vec3(1.0, 0.961, 0.898);

varying vec3 ground_position;
varying vec3 ground_normal;

void vertex() {
	ground_position = VERTEX;
	ground_normal = NORMAL;
}

float deposit(vec2 point, vec2 center, vec2 width) {
	return 1.0 - smoothstep(0.32, 1.0, length((point - center) / width));
}

void fragment() {
	vec2 point = ground_position.xz;
	// Vary the edges of the deposits at two scales to keep the sand edge irregular.
	float drift = sin(point.x * 0.22 + point.y * 0.33) * 0.68
		+ cos(point.y * 0.51 - point.x * 0.47) * 0.37;
	vec2 bank = point + vec2(drift * 2.2, drift * -1.3);
	float approach_weight = smoothstep(15.0, 21.0, bank.y) * (1.0 - smoothstep(49.0, 66.0, bank.y));
	approach_weight *= 1.0 - smoothstep(27.0, 43.0, abs(bank.x));
	float ledges = max(deposit(bank, vec2(-20.6, 26.0), vec2(8.0, 10.2)),
		deposit(bank, vec2(26.0, 33.5), vec2(10.0, 9.7)));
	ledges = max(ledges, deposit(bank, vec2(-23.8, 35.9), vec2(6.2, 10.0)) * 0.84);
	float road_x = 1.48 * sin((point.y - 13.0) * 0.14);
	float road = 1.0 - smoothstep(1.0, 4.1 + drift * 0.5, abs(point.x - road_x));
	float sand_mix = clamp(approach_weight * (0.52 + 0.27 * drift + 0.28 * ledges) * (1.0 - road * 0.46), 0.0, 1.0);
	float rock_mix = smoothstep(0.35, 0.93, ledges + drift * 0.20) * approach_weight;
	// Outside the road, shaded fans collect coarser fragments while wind lows
	// of the same terrain profile retain a soft bed of fine sand.
	float slope = 1.0 - normalize(ground_normal).y;
	float crosswind = sin(point.x * 0.075 + point.y * 0.093 + 0.85 * cos(point.y * 0.067));
	float windage = sin(point.x * 0.31 - point.y * 0.21 + 0.72 * crosswind);
	float terrace = smoothstep(0.056, 0.19, slope);
	float exposed = smoothstep(8.0, 28.0, abs(point.x) + max(0.0, point.y - 14.0));
	float gravel_fields = smoothstep(0.40, 0.92, terrace * 0.8 + crosswind * 0.22 + windage * 0.12);
	sand_mix = max(sand_mix, exposed * (0.27 + 0.16 * crosswind) * (1.0 - terrace * 0.58));
	rock_mix = max(rock_mix, exposed * gravel_fields * 0.48);

	// Coarse sediment follows the foot of the ridge. Exposed slopes carry more stone.
	float flank_x = abs(bank.x);
	float flank_weight = smoothstep(19.0, 30.0, flank_x) * (1.0 - smoothstep(62.0, 76.0, flank_x));
	flank_weight *= smoothstep(31.0, 45.0, bank.y) * (1.0 - smoothstep(77.0, 108.0, bank.y));
	if (flank_weight > 0.001) {
		float fan = max(deposit(bank, vec2(-39.0, 51.0), vec2(20.0, 17.5)),
			deposit(bank, vec2(43.7, 52.3), vec2(23.0, 17.2)));
		float rise = smoothstep(0.030, 0.215, 1.0 - normalize(ground_normal).y);
		float channel_axis = 35.0 + 5.2 * sin(bank.y * 0.087 + (bank.x < 0.0 ? 1.0 : -0.5));
		float channel = 1.0 - smoothstep(1.15, 5.3, abs(flank_x - channel_axis));
		float sediment = clamp(0.48 + drift * 0.32 + fan * 0.29 - channel * 0.26, 0.0, 1.0);
		float seams = smoothstep(0.32, 0.78, fan * 0.72 + rise * 0.65 + drift * 0.24 - channel * 0.30);
		sand_mix = max(sand_mix, flank_weight * sediment);
		rock_mix = max(rock_mix, flank_weight * seams * 0.86);
	}

	// Keep the large deposits at a distance and reserve their microrelief for closer views.
	vec3 to_camera = CAMERA_POSITION_WORLD - ground_position;
	float detail = 1.0 - smoothstep(1156.0, 3600.0, dot(to_camera, to_camera));
	vec3 base = texture(basin_color, UV).rgb * basin_tint;
	vec2 normal_xy = (texture(basin_normal, UV).rg - 0.5) * 0.67;
	float roughness = texture(basin_roughness, UV).g;
	float cavity = 1.0;

	// Rotate the 2.5 m scan relative to the existing sand and to the mechanical tracks.
	mat2 turn = mat2(vec2(0.79, 0.61), vec2(-0.61, 0.79));
	vec2 grit_uv = turn * point * 0.4;
	vec2 grit_dx = dFdx(grit_uv);
	vec2 grit_dy = dFdy(grit_uv);
	vec2 rock_uv = point * 0.29 + vec2(0.52, 0.31);
	vec2 rock_dx = dFdx(rock_uv);
	vec2 rock_dy = dFdy(rock_uv);
	if (sand_mix > 0.001) {
		vec3 grit = textureGrad(grit_color, grit_uv, grit_dx, grit_dy).rgb;
		base = mix(base, grit * vec3(1.08, 1.07, 1.03), sand_mix);
		if (detail > 0.001) {
			vec2 grit_bump = (textureGrad(grit_normal, grit_uv, grit_dx, grit_dy).rg - 0.5) * 0.88;
			vec2 grit_finish = textureGrad(grit_surface, grit_uv, grit_dx, grit_dy).rg;
			float detail_mix = sand_mix * detail;
			normal_xy = mix(normal_xy, transpose(turn) * grit_bump, detail_mix);
			roughness = mix(roughness, grit_finish.g, detail_mix);
			cavity = mix(cavity, grit_finish.r, detail_mix * 0.48);
		}
	}
	if (rock_mix > 0.001) {
		vec3 stone = textureGrad(stone_color, rock_uv, rock_dx, rock_dy).rgb;
		base = mix(base, stone * vec3(1.02, 0.94, 0.84), rock_mix);
		if (detail > 0.001) {
			vec2 stone_bump = (textureGrad(stone_normal, rock_uv, rock_dx, rock_dy).rg - 0.5) * 0.84;
			vec2 stone_finish = textureGrad(stone_surface, rock_uv, rock_dx, rock_dy).rg;
			float detail_mix = rock_mix * detail;
			normal_xy = mix(normal_xy, stone_bump, detail_mix);
			roughness = mix(roughness, stone_finish.g, detail_mix);
			cavity = mix(cavity, stone_finish.r, detail_mix * 0.58);
		}
	}

	// Several orienting curves prevent ruler-straight bands. Suppress the
	// short wave once it becomes subpixel at the horizon or at a grazing angle.
	float wave = dot(bank, vec2(0.35, 0.936)) * 29.5 + 2.8 * sin(point.x * 0.25 - point.y * 0.11);
	float wave_fine = wave * 1.71 + 0.92 * sin(point.y * 0.84 + point.x * 0.46);
	float ripple_mask = 1.0 - smoothstep(0.32, 1.68, fwidth(wave));
	float ripple_fine_mask = 1.0 - smoothstep(0.28, 1.32, fwidth(wave_fine));
	float ripples = (cos(wave) + cos(wave_fine) * ripple_fine_mask * 0.27) * ripple_mask;
	float sheltered = (1.0 - rock_mix) * (1.0 - road * 0.80) * (1.0 - terrace * 0.67);
	normal_xy += vec2(0.35, 0.936) * ripples * sheltered * detail * 0.069;
	float sediment_tone = 0.95 + 0.079 * crosswind + 0.030 * windage;
	base *= sediment_tone + sin(wave) * ripple_mask * sheltered * 0.025;
	ALBEDO = base * COLOR.rgb;
	NORMAL_MAP = vec3(normal_xy + 0.5, 1.0);
	ROUGHNESS = roughness;
	SPECULAR = 0.22;
	AO = cavity;
}
