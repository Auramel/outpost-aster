shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
uniform sampler2D atlas : filter_linear_mipmap_anisotropic, repeat_disable;

void fragment() {
	vec3 mask = texture(atlas, UV).rgb;
	vec2 grit = floor(UV2 * vec2(682.,395.));
	float wear = fract(52.982 * fract(dot(grit,vec2(.06711, .005837))));
	float edge = smoothstep(.29,.50,abs(UV2.x - .5));
	bool paint = COLOR.g > .5;
	ALBEDO = mix(vec3(.026,.019,.012),vec3(.69,.585,.408),COLOR.r);
	ALPHA = mask.r * (1.0 - edge * .3 * step(.74, wear)) * .96;
	METALLIC = paint ? .08 : .49;
	ROUGHNESS = (paint ? .78 : .49) + wear*.12;
	NORMAL_MAP = vec3(paint ? 1.-mask.gb : mask.gb, 1.);
	NORMAL_MAP_DEPTH = paint ? .4 : .98;
}
