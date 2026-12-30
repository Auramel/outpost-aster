shader_type spatial;
render_mode cull_disabled;

uniform sampler2D print_map : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D weave : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D orm : filter_linear_mipmap, repeat_enable;
uniform float relief;
uniform bool cloth;

void fragment() {
	// Keep the original print islands, wear and fine threads in UV space.
	vec3 ink = texture(print_map,UV).rgb;
	float light = dot(ink,vec3(.30,.58,.12));
	float sage = 1.-smoothstep(.012,.077,ink.r-ink.g);
	vec3 dye = mix(vec3(1.09,.73,.46),vec3(1.19,.84,.51),smoothstep(.08,.27,light));
	dye = mix(dye,vec3(1.03,.82,.58),smoothstep(.32,.68,light));
	dye = mix(dye,vec3(.89,.59,.31),sage);
	ALBEDO = COLOR.rgb*light*dye*.72;
	NORMAL_MAP = texture(weave,UV).rgb;
	NORMAL_MAP_DEPTH = relief;
	vec2 surface = texture(orm,UV).rg;
	ROUGHNESS = surface.g;
	AO = cloth ? surface.r : 1.;
}
