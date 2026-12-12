shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, world_vertex_coords;

#include "res://assets/art/canyon_air.gdshaderinc"

uniform vec3 moonward = vec3(0.0, 0.4, 0.9165);
uniform float moonlight = 0.0;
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
	float facing = max(dot(normal, moonward), 0.0);

	float bedding = sin(world_position.y * 0.24 + world_position.x * 0.018 + world_position.z * 0.023);
	float weathering = smoothstep(0.26, 0.85, normal.y + bedding * 0.11);
	vec3 stone = mix(vec3(0.012, 0.017, 0.031), vec3(0.032, 0.038, 0.055), weathering);
	stone *= 0.50 + facing * facing * 0.95;
	vec3 haze = vec3(0.023, 0.034, 0.063) * (1.12 - 0.20 * smoothstep(0.012, 0.22, altitude));
	float extinction = mix(0.0040, 0.00205, smoothstep(76.0, 235.0, clear_distance));
	float transmission = exp(-distance_to_eye * extinction);
	float floor_mist = 1.0 - smoothstep(0.035, 0.118, altitude);
	haze = mix(haze, vec3(0.034, 0.047, 0.071), floor_mist * 0.62);
	vec3 shaded = mix(haze, stone, transmission * (1.0 - floor_mist * 0.64));
	vec3 night = mix(vec3(0.00055, 0.00078, 0.00137), vec3(0.0015, 0.0023, 0.0044), 1.0 - transmission);
	shaded = mix(night, shaded, moonlight);
	ALBEDO = mix(shaded, canyon_dust(altitude, moonlight), smoothstep(0.02, 0.99, storm));
}
