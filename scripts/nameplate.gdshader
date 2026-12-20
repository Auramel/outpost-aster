shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
uniform sampler2D atlas : filter_linear_mipmap_anisotropic, repeat_disable;

float grit(vec2 p) {
	vec3 v = fract(vec3(p.xyx) * vec3(0.113,0.109,0.187));
	v += dot(v, v.yzx + 17.9);
	return fract((v.x + v.y) * v.z);
}

void fragment() {
	vec2 dist = vec2(0.495, 0.275) - abs(UV2);
	float edge = min(dist.x,dist.y);
	float grain = grit(floor(UV2*vec2(98.,751.)));
	float dust = (1.0 - smoothstep(.0, .1, edge)) * (0.28 + 0.36*grain);
	vec3 steel = vec3(.35,.293,.218) * (.93 + .14*grain);
	vec3 face = mix(steel, vec3(.18,.116,.058), dust);
	vec3 stamp = texture(atlas, UV).rgb;
	float ink = stamp.r * step(.9, COLOR.r);
	NORMAL_MAP = vec3(.5, .5, 1.);
	if (COLOR.r > .9) {
		NORMAL_MAP = vec3(stamp.gb, 1.);
		NORMAL_MAP_DEPTH = .84;
	} else {
		face *= COLOR.r > .2 && COLOR.r < .5 ? .31 : 1.24;
	}
	ALBEDO = mix(face, vec3(.021,.017,.013), ink);
	METALLIC = mix(.70 - .32 * dust,.18,ink);
	ROUGHNESS = mix(.36 + .10*grain + .22*dust,.68,ink);
}
