shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, world_vertex_coords;

#include "res://assets/art/canyon_air.gdshaderinc"

uniform vec3 sunward = vec3(0.0, 1.0, 0.0);
uniform float daylight = 1.0;
uniform float sunset = 0.0;
uniform float storm = 0.0;
uniform float clear_distance = 180.0;

varying vec3 world_position;
varying vec3 rock_normal;

void vertex() {
	world_position = VERTEX;
	rock_normal = NORMAL;
}

void fragment() {
	vec3 ray = world_position - CAMERA_POSITION_WORLD;
	float distance_to_eye = length(ray);
	float altitude = max(ray.y / distance_to_eye, 0.0);
	vec3 normal = normalize(rock_normal);
	float facing = max(dot(normal, sunward), 0.0);

	// Show the faces and gullies at the middle distance before they dissolve in haze.
	float grain = sin(world_position.x * 0.071 + world_position.z * 0.056);
	float bedding = sin(world_position.y * 0.26 + world_position.x * 0.018 + world_position.z * 0.023 + grain * 0.66);
	float terraces = 0.5 + 0.5 * sin(world_position.y * 0.48 + grain * 0.76);
	float weathering = smoothstep(0.26, 0.85, normal.y + bedding * 0.11);
	vec3 stone = mix(vec3(0.17, 0.113, 0.077), vec3(0.28, 0.206, 0.136), weathering);
	vec3 key = mix(vec3(0.98, 1.01, 1.08), vec3(1.38, 0.98, 0.60), sunset);
	stone *= mix(vec3(0.89, 0.85, 0.83), vec3(1.14, 1.07, 0.99), terraces * (0.65 + abs(bedding) * 0.30));
	stone *= 0.39 + key * (facing * facing * 0.98);
	vec3 haze = mix(vec3(0.404, 0.477, 0.554), vec3(0.53, 0.407, 0.334), sunset * 0.74);
	haze *= 1.12 - 0.20 * smoothstep(0.012, 0.22, altitude);
	float extinction = mix(0.0040, 0.00189, smoothstep(76.0, 235.0, clear_distance));
	float transmission = exp(-distance_to_eye * extinction);
	float floor_mist = 1.0 - smoothstep(0.035, 0.118, altitude);
	vec3 mist = mix(vec3(0.49, 0.54, 0.59), vec3(0.56, 0.47, 0.39), sunset);
	haze = mix(haze, mist, floor_mist * 0.62);
	vec3 shaded = mix(haze, stone, transmission * (1.0 - floor_mist * 0.64));
	vec3 night = mix(vec3(0.00055, 0.00078, 0.00137), vec3(0.0015, 0.0023, 0.0044), 1.0 - transmission);
	shaded = mix(night, shaded, daylight);
	ALBEDO = mix(shaded, canyon_dust(altitude, daylight), smoothstep(0.02, 0.99, storm));
}
