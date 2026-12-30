shader_type spatial;

uniform vec3 finish : source_color;
varying vec3 local;

void vertex() {
	local = VERTEX;
}

float grain(vec2 p) {
	vec3 v = fract(vec3(p.xyx)*vec3(.1031,.103,.0973));
	v += dot(v,v.yzx+33.33);
	return fract((v.x+v.y)*v.z);
}

void fragment() {
	vec2 p = local.xy+vec2(.34,.67)*local.z;
	float speck = grain(floor(p*3.));
	float brush = grain(floor(p*vec2(.32,4.)));
	vec2 edge = min(UV,1.-UV)/max(fwidth(UV),vec2(.0001));
	float bevel = 1.-smoothstep(.0,1.3,min(edge.x,edge.y));
	float wear = bevel*(.12+.18*brush+.12*speck);
	ALBEDO = finish*(.67+.31*speck+.33*brush)+vec3(.22,.23,.25)*wear;
	METALLIC = .44;
	ROUGHNESS = .59-.24*wear;
}
