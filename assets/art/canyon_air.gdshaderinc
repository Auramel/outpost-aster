vec3 canyon_dust(float altitude, float moonlight) {
	vec3 at_horizon = mix(vec3(0.002, 0.0016, 0.003), vec3(0.080, 0.063, 0.070), moonlight);
	vec3 aloft = mix(vec3(0.0007, 0.001, 0.002), vec3(0.032, 0.039, 0.056), moonlight);
	return mix(aloft, at_horizon, 1.0 - smoothstep(0.06, 0.45, altitude));
}
