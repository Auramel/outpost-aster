shader_type spatial;

instance uniform vec2 road_half_extents = vec2(5.0, 5.0);
uniform sampler2D concrete_color : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D concrete_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D concrete_arm : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D deposited_sand : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
varying vec2 world_plan;
varying vec2 paved_plan;

void vertex() {
	paved_plan = VERTEX.xz;
	world_plan = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec2 meters_to_edge = road_half_extents - abs(paved_plan);
	float edge = min(meters_to_edge.x, meters_to_edge.y);
	bool oriented_x = road_half_extents.x > road_half_extents.y;
	vec2 lanes = oriented_x ? paved_plan.yx : paved_plan;
	vec3 raw = texture(concrete_color, world_plan * 0.53).rgb * vec3(0.82, 0.79, 0.71);
	vec3 arm = texture(concrete_arm, world_plan * 0.53).rgb;
	vec3 sand = texture(deposited_sand, world_plan * 0.46).rgb;
	float dust_grain = texture(deposited_sand, world_plan * 0.13).r;
	float dust = 1.0 - smoothstep(0.0, 0.57 + dust_grain * 1.16, edge);
	float cracked_seam = smoothstep(0.003, 0.011, abs(fract(lanes.y / 5.65 + 0.38) - 0.5));
	float lane_edge = 1.0 - smoothstep(0.041, 0.073,
		abs((oriented_x ? meters_to_edge.y : meters_to_edge.x) - 0.45));
	float painted = lane_edge * smoothstep(0.21, 0.24, fract(lanes.y * 0.135 + 0.42)) * 0.66;
	vec3 paved = mix(raw * mix(0.72, 1.0, cracked_seam), vec3(0.32, 0.21, 0.095), painted);
	ALBEDO = mix(paved, sand, dust);
	ROUGHNESS = mix(max(0.67, arm.g), 0.94, dust);
	AO = mix(arm.r, 0.98, dust * 0.75);
	NORMAL_MAP = texture(concrete_normal, world_plan * 0.53).rgb;
	NORMAL_MAP_DEPTH = (1.0 - dust) * 0.43;
}
