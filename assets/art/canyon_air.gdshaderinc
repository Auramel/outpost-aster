vec3 canyon_dust(float altitude, float daylight) {
	vec3 at_horizon = mix(vec3(0.004, 0.003, 0.002), vec3(0.49, 0.32, 0.19), daylight);
	vec3 aloft = mix(vec3(0.002, 0.002, 0.003), vec3(0.27, 0.23, 0.20), daylight);
	return mix(aloft, at_horizon, 1.0 - smoothstep(0.06, 0.45, altitude));
}
