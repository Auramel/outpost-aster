shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;

uniform sampler2D terrain : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dust : filter_linear_mipmap, repeat_enable;
uniform float aspect = 1.777778;
uniform float rotation_angle = 0.0;
uniform vec2 wind = vec2(0.0);

float cell_hash(vec2 cell) {
	vec3 value = fract(vec3(cell.xyx) * 0.1031);
	value += dot(value, value.yzx + 33.33);
	return fract((value.x + value.y) * value.z);
}

vec3 stars(vec2 pos) {
	vec2 grid = pos * 255.0;
	vec2 cell = floor(grid);
	float seed = cell_hash(cell);
	vec2 offset = mix(vec2(0.17), vec2(0.83), vec2(seed, cell_hash(cell + 71.9)));
	float distance_to_star = length(fract(grid) - offset);
	float core = 1.0 - smoothstep(0.02, 0.23, distance_to_star);
	float bright = smoothstep(0.986, 1.0, seed);
	return mix(vec3(0.42, 0.61, 0.98), vec3(1.0, 0.79, 0.60), offset.y) * core * bright;
}

void fragment() {
	vec2 screen = SCREEN_UV;
	vec2 pos = vec2(screen.x * aspect, screen.y);
	const float radius = 4.39284;
	vec2 center = vec2(2.22487 + (aspect - 1.777778) * 0.73, 4.40495);
	vec2 sphere = (pos - center) / radius;
	float altitude = (length(sphere) - 1.0) * radius;
	float pixel = fwidth(altitude);
	float inside = 1.0 - smoothstep(-pixel, pixel, altitude);
	float top_light = smoothstep(0.18, 0.99, screen.x - screen.y * 0.26);
	float nebula = texture(dust, pos * vec2(0.46, 0.76) + vec2(0.14, 0.58)).r;
	float band = exp(-12.0 * abs(pos.x - (1.42 - pos.y * 1.42)));
	vec3 space = vec3(0.002, 0.003, 0.005);
	space += vec3(0.006, 0.013, 0.023) * band * smoothstep(0.36, 0.83, nebula);
	space += stars(pos) * mix(0.13, 0.38, band);

	vec3 air = vec3(0.065, 0.17, 0.32) * exp(-max(altitude, 0.0) * 164.0);
	air += vec3(0.017, 0.044, 0.084) * exp(-max(altitude, 0.0) * 53.0);
	air *= mix(0.37, 1.37, top_light);
	space += air;

	if (inside > 0.0) {
		vec3 normal = vec3(sphere.x, -sphere.y, sqrt(max(0.0, 1.0 - dot(sphere, sphere))));
		vec2 tilt = mat2(vec2(0.95, 0.31225), vec2(-0.31225, 0.95)) * normal.yz;
		float longitude = atan(normal.x, tilt.y) + rotation_angle;
		float latitude = asin(clamp(tilt.x, -1.0, 1.0));
		vec2 map_uv = vec2(0.81 + longitude * 0.87 + (latitude - 0.8) * 0.19, 1.16 - latitude * 0.79);
		map_uv = 1.0 - abs(fract(map_uv * 0.5) * 2.0 - 1.0);
		vec3 land = texture(terrain, map_uv).rgb;
		land = pow(land, vec3(1.44));
		float sun = clamp(dot(normal, normalize(vec3(0.62, 0.59, 0.24))) + 0.26, 0.10, 1.0);
		land *= vec3(1.65, 1.39, 1.28) * sun;
		float daylight = smoothstep(-0.10, 0.91, screen.x - screen.y * 0.25);
		land *= mix(0.24, 1.19, daylight);

		vec2 cloud_uv = vec2(sphere.x - sphere.y * 0.25, normal.z * 0.54 + sphere.x * 0.38);
		float broad = texture(dust, cloud_uv * vec2(3.0, 3.9) + wind).r;
		float filaments = texture(dust, cloud_uv * vec2(7.5, 6.8) - wind + 0.34).r;
		float clouds = smoothstep(0.49, 0.79, broad * 0.80 + filaments * 0.20);
		float perspective = pow(1.0 - normal.z, 3.8);
		land = mix(land, vec3(0.62, 0.40, 0.24) * sun * (0.32 + daylight * 0.78), clouds * 0.47);
		land = mix(land, vec3(0.30, 0.272, 0.252) * mix(0.30, 1.1, top_light), perspective * 0.50);
		land += vec3(0.20, 0.35, 0.49) * exp(min(altitude, 0.0) * 182.0) * mix(0.36, 1.0, top_light);
		land += vec3(0.92, 0.78, 0.61) * exp(min(altitude, 0.0) * 405.0) * top_light * top_light;
		space = mix(space, land, inside);
	}

	float flank = 1.0 - smoothstep(0.13, 0.92, pos.x);
	float falloff = length((screen - vec2(0.70, 0.46)) * vec2(0.86, 0.64));
	ALBEDO = space * (1.0 - flank * 0.88) * (1.0 - falloff * 0.30);
}
