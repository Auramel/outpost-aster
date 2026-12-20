shader_type spatial;
render_mode cull_back, specular_schlick_ggx;

varying vec3 local;
varying vec3 paint;
varying float signal_strength;
void vertex() {
	local = VERTEX;
	paint = COLOR.rgb;
	signal_strength = 1.0 - COLOR.a;
}

float grit(vec2 p) {
	vec3 v = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
	v += dot(v, v.yzx + 33.33);
	return fract((v.x + v.y) * v.z);
}
void fragment() {
	vec2 uv = local.xy + local.z * vec2(.37, .49);
	float grains = grit(floor(uv * 570.0));
	float brush = grit(floor(uv * vec2(20.0, 360.0)));
	float wear = grit(floor(uv * vec2(97., 137.)));
	float steel = smoothstep(.08, .51, paint.b) * (1.0-smoothstep(.04,.31,paint.r-paint.b));
	float dirt = (1.0 - smoothstep(-.41,.48,local.y));
	vec3 coat = pow(paint, vec3(2.2));
	float pitting = step(.972, wear)*step(.46,grains);
	coat *= .87 + grains * .18 + brush * .13 - dirt * .17;
	coat = mix(coat, vec3(.092,.074,.054), pitting * .62);
	ALBEDO = coat;
	EMISSION = signal_strength * vec3(2.4, .58, .068);
	METALLIC = mix(.24,.69,steel);
	ROUGHNESS = clamp(.58 + brush * .12 - steel * .19 + dirt * .13 + pitting * .06, .31, .87);
}
