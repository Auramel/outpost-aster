shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

uniform sampler2D plate : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D scars : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D relief : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D abraded : filter_linear_mipmap, repeat_enable;
uniform sampler2D sediment : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D wind_field : filter_linear, repeat_enable;
uniform vec3 paint : source_color;
uniform float dry_red;
uniform vec2 alloy;
uniform bool reinforced;
instance uniform vec2 reinforcement = vec2(0.0);

varying vec4 border;
varying vec3 exposure;

void vertex() {
	// All buildings are in metres. Only the sliding leaves are scaled.
	// Keep translation out of the texture frame so the finish moves with them.
	float size = length(MODEL_MATRIX[0].xyz);
	vec3 p = VERTEX * size;
	vec3 axis = abs(NORMAL.y) > .85 ? vec3(0.,0.,-1.) : vec3(0.,1.,0.);
	TANGENT = normalize(cross(axis, NORMAL));
	BINORMAL = cross(NORMAL, TANGENT);
	UV = vec2(dot(p, TANGENT), dot(p, BINORMAL)) + dot(p, NORMAL) * vec2(.93,1.31);
	border = CUSTOM0 * size;
	// Recover the large-scale wind deposits baked into linear COLOR_0.
	float dust = clamp((COLOR.r - dry_red) / max(.46 - dry_red, .09), 0., .64);
	exposure = vec3(dust, NORMAL.y, (MODEL_MATRIX * vec4(VERTEX, 1.)).y);
}

float drift(vec2 p) {
	vec2 w = smoothstep(vec2(0.), vec2(1.), fract(p));
	return texture(wind_field, (floor(p) + w + .5) / vec2(textureSize(wind_field, 0))).r;
}

void fragment() {
	vec2 surface = UV * .64;
	vec3 wear = texture(scars, surface).rgb;
	vec3 sheet = texture(plate, UV * .32).rgb;
	float rough = texture(abraded, surface).r;
	vec3 sand = texture(sediment, UV * .67).rgb;
	float grit = clamp((sand.r - .18) * 2.8, -.38, .52);
	vec2 flow = vec2(UV.x * .61 - UV.y * .34, UV.y * .83 + UV.x * .41);
	float patch = drift(flow);
	float streak = drift(flow * vec2(4.5, 6.8) + patch * 2.);
	float wind = .59 * patch + .41 * streak + grit * .34 + (sheet.g - .07) * 1.1;

	// Four distances from the import pass, including the bottom lip in x.
	float span = min(border.x + border.z, border.y + border.w);
	float broad = smoothstep(.045, .34, span);
	float edge = min(min(border.x,border.z), min(border.y,border.w));
	float lip = 1. - smoothstep(.0, .065 + .14 * patch, border.x);
	float joint = 1. - smoothstep(.0, .075 + .20 * patch, edge);
	float up = smoothstep(.08, .95, exposure.y);
	float base = 1. - smoothstep(.0, .45 + .47 * patch, abs(exposure.z));
	float catchment = broad * mix(lip, joint, up) * smoothstep(-.4,.1,exposure.y);
	float load = exposure.x * .28 + .026 * up + .42 * base + .38 * catchment;
	float dust = smoothstep(.195, .56, load + (wind - .5) * (.34 + .38 * up));
	dust = clamp(dust * .78 + load * .19, .0, .94);

	vec2 grade = reinforced ? reinforcement : vec2(0.);
	vec3 finish = mix(paint, vec3(.25,.33,.41), grade.x * .42);
	float scuff = clamp(.55 + wear.g * 1.95 + (sheet.g - .07) * 5.3, .39, 1.65);
	finish *= scuff * (.9 + .18 * patch);
	float scoring = wear.g - .205;
	finish *= 1. + clamp(scoring * .74, -.12, .23);
	float oxide = smoothstep(.002,.063,wear.r - wear.b);
	finish = mix(finish, vec3(.092,.048,.025), oxide * .38 * smoothstep(.24,.75,patch));
	float footprint = max(fwidth(edge), .001);
	float rubbed = (1. - smoothstep(.0, .012 + .014 * streak + footprint, edge))
		* (.016 / (.016 + footprint)) * smoothstep(.018,.09,span);
	float polish = rubbed * smoothstep(.28,.65,wind + wear.g * .54);
	finish *= 1. - .27 * joint * broad;
	finish = mix(finish, vec3(.38,.415,.42), polish * .84);
	vec3 mineral = vec3(.33,.19,.085) * (.97 + grit * .61 + (patch - .5) * .24);
	ALBEDO = mix(finish, mineral, dust);
	METALLIC = mix(mix(alloy.x + grade.y * .10, .91, polish), .015, dust);
	float satin = alloy.y + (rough - .56) * .76 + (sheet.g - .07) * .85 + (patch - .5) * .10 - .05 * grade.y - scoring * .47;
	ROUGHNESS = mix(clamp(satin - polish * .13, .27, .68), .91, dust);
	// Tilt the highlight across the last few millimetres of a plate.
	vec2 dx = dFdx(UV);
	vec2 dy = dFdy(UV);
	vec2 slope = dFdx(edge) * vec2(dy.y,-dy.x) + dFdy(edge) * vec2(-dx.y,dx.x);
	float det = dx.x * dy.y - dy.x * dx.y;
	slope *= sign(det) / max(abs(det), .0000001);
	NORMAL_MAP = texture(relief, surface).rgb;
	NORMAL_MAP.xy -= clamp(slope, vec2(-1.), vec2(1.)) * (.34 * rubbed);
	NORMAL_MAP_DEPTH = mix(.71, .18, dust);
}
