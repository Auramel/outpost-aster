shader_type sky;

#include "res://assets/art/canyon_air.gdshaderinc"

uniform sampler2D panorama : source_color, filter_linear, repeat_enable;
uniform sampler2D moon_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 moonward = vec3(0.0, 0.4, 0.9165);
uniform float moonlight = 0.0;
uniform float dust_storm = 0.0;
uniform vec3 sunward = vec3(0.0, 0.8, 0.6);
uniform float daylight = 0.0;
uniform float heat = 0.0;
uniform float darkness = 0.0;

uniform float moon_radius = 0.054;

float stars(vec3 direction) {
	vec3 cell = floor(direction * 390.0);
	float seed = fract(sin(dot(cell, vec3(127.1, 311.7, 74.7))) * 43758.5453);
	float center = length(fract(direction * 390.0) - 0.5);
	return step(0.997, seed) * (1.0 - smoothstep(0.08, 0.42, center));
}

void sky() {
	vec3 sample_color = texture(panorama, SKY_COORDS).rgb;
	float altitude = max(EYEDIR.y, 0.0);
	vec3 sky_color = vec3(0.0);
	// At full daylight the final mix has no lunar contribution.
	if (daylight < 1.0) {
		float horizon = exp(-9.0 * altitude);
		float moon_angle = max(dot(EYEDIR, moonward), 0.0);
		sky_color = sample_color * mix(vec3(0.001, 0.002, 0.005), vec3(0.001, 0.010, 0.031), moonlight);
		sky_color += mix(vec3(0.00035, 0.0007, 0.002), vec3(0.0004, 0.001, 0.006), moonlight);
		sky_color += vec3(0.003, 0.006, 0.014) * horizon * mix(0.65, 1.0, moonlight);
		// Backscatter along the dusty horizon, strongest toward the moon.
		sky_color += vec3(0.009, 0.075, 0.143) * horizon * moonlight * (0.32 + 0.68 * moon_angle);
		float cirrus = smoothstep(0.18, 0.82, sample_color.r) * smoothstep(0.05, 0.32, altitude);
		sky_color += vec3(0.003, 0.044, 0.079) * cirrus * moonlight;
		sky_color += vec3(0.125, 0.030, 0.050) * horizon * horizon * moonlight;
		float sky_fill = mix(1.0, 0.15, darkness);
		sky_color *= sky_fill;
		if (AT_CUBEMAP_PASS) {
			sky_color += vec3(0.004, 0.008, 0.016) * altitude * (1.0 - moonlight) * sky_fill;
		} else {
			float star_visibility = smoothstep(0.05, 0.35, altitude) * mix(1.0, 0.47, moonlight) * mix(1.0, 0.45, darkness);
			sky_color += vec3(0.65, 0.76, 1.0) * stars(EYEDIR) * star_visibility;
		}
		sky_color += vec3(0.075, 0.58, 1.0) * moonlight * (pow(moon_angle, 56.0) * 0.026 + pow(moon_angle, 320.0) * 0.23);
		if (moonward.y > -moon_radius && moon_angle > sqrt(1.0 - moon_radius * moon_radius)) {
			vec3 moon_right = normalize(cross(moonward, vec3(0.0, 1.0, 0.0)));
			vec3 moon_up = cross(moon_right, moonward);
			vec2 disk = vec2(dot(EYEDIR, moon_right), dot(EYEDIR, moon_up)) / moon_radius;
			float radius = length(disk);
			float coverage = (1.0 - smoothstep(0.975, 1.0, radius)) * smoothstep(-0.002, 0.006, EYEDIR.y);
			float face_depth = sqrt(max(1.0 - dot(disk, disk), 0.0));
			vec2 moon_uv = vec2(0.5 + atan(disk.x, max(face_depth, 0.0001)) / TAU,
				0.5 - asin(clamp(disk.y, -1.0, 1.0)) / PI);
			vec3 albedo = textureLod(moon_albedo, moon_uv, 0.0).rgb;
			vec3 face = albedo * vec3(2.15, 3.45, 4.0) * mix(0.6, 1.0, face_depth);
			sky_color = mix(sky_color, face, coverage * (0.45 + 0.55 * sqrt(moonlight)));
		}
	}
	if (daylight > 0.0) {
		float sun_angle = max(dot(EYEDIR, sunward), 0.0);
		float haze = exp(-4.6 * altitude);
		vec3 amber = mix(vec3(1.35, 0.54, 0.20), vec3(1.06, 0.88, 0.68), heat);
		vec3 zenith = mix(vec3(0.085, 0.135, 0.215), vec3(0.14, 0.32, 0.60), heat);
		vec3 air = mix(zenith, amber, haze * (0.50 + 0.45 * sun_angle));
		float clouds = smoothstep(0.19, 0.76, sample_color.r);
		vec3 veil = mix(vec3(0.45, 0.49, 0.53), amber, pow(sun_angle, 5.0));
		vec3 day = mix(air, veil * (0.42 + sample_color), clouds);
		day += amber * (0.33 * pow(sun_angle, 9.0) + 1.4 * pow(sun_angle, 260.0));
		if (!AT_CUBEMAP_PASS) {
			float disk = smoothstep(0.99990, 0.99996, sun_angle);
			day += amber * disk * (8.0 - 6.7 * clouds) * smoothstep(0.0, 0.02, altitude);
		}
		sky_color = mix(sky_color, day, daylight);
	}
	if (dust_storm > 0.0) {
		// Scattering is denser across the canyon floor and thins toward the zenith.
		float low_dust = 1.0 - smoothstep(0.06, 0.45, altitude);
		vec3 dust = canyon_dust(altitude, moonlight) * mix(1.0, 0.34, darkness);
		dust = mix(dust, mix(vec3(0.20, 0.11, 0.055), vec3(0.37, 0.20, 0.085), low_dust), daylight);
		float dusty_air = (0.88 + 0.12 * low_dust) * dust_storm;
		sky_color = mix(sky_color, dust, dusty_air);
	}
	COLOR = sky_color;
}
