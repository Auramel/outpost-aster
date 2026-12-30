shader_type canvas_item;

uniform sampler2D housing : filter_linear, repeat_disable;
uniform float zoom;
uniform vec2 kick;

float rounded(vec2 p, vec2 half_size, float corner) {
	vec2 d = abs(p)-half_size+corner;
	return length(max(d,vec2(0.)))+min(max(d.x,d.y),0.)-corner;
}

void fragment() {
	float h = 1./SCREEN_PIXEL_SIZE.y;
	float settle = smoothstep(.13,1.,zoom);
	vec2 aim = (UV-.5)/SCREEN_PIXEL_SIZE*(563./h);
	vec2 p = (aim-vec2(67.,31.)*(1.-settle)+kick*563.)/mix(.5,1.,settle);
	vec2 uv = (p+vec2(500.,281.5))/vec2(1000.,563.);
	float aa = max(.56,390./h);

	// Only the metal and the controls use the supplied photograph.
	// The aperture and the view around the hood stay transparent.
	float x = abs(p.x);
	float cap = rounded(vec2(p.x,p.y-25.-.00059*p.x*p.x),vec2(126.,129.),43.);
	float wall = 126.+clamp((p.y+19.)*.116,0.,19.);
	float lower = max(x-wall,-22.-p.y);
	float mount = max(x-164.-.21*(p.y-192.),192.-p.y);
	mount = max(mount,1.3*(x-155.)-p.y+191.);
	mount = max(mount,18.*(x-165.)-p.y+192.);
	float shell = min(cap,min(lower,mount));
	vec2 lens = vec2(p.x,p.y+5.-.00027*p.x*p.x);
	float window = rounded(lens,vec2(105.,78.),28.);
	float rim = max(shell,-window);
	float metal = 1.-smoothstep(-aa,aa,rim);
	float pane = 1.-smoothstep(-aa,aa,window);
	vec3 steel = texture(housing,uv).rgb;
	steel = pow(steel,vec3(.84))*vec3(1.05,.94,.86);
	steel += vec3(.105,.14,.155)*exp(-abs(rim)*.56);
	float bevel = exp(-abs(window)*.115);
	vec3 tint = mix(vec3(.015,.085,.12),steel,metal);
	float alpha = max(metal,pane*(.095+bevel*.54));
	tint += vec3(.04,.12,.17)*bevel;

	float r = length(aim);
	vec2 d = abs(aim);
	float index = max(min(d.x,d.y)-.64,abs(max(d.x,d.y)-17.5)-2.5);
	float line = min(min(abs(r-16.)-.72,r-1.58),index);
	float core = 1.-smoothstep(-aa,aa,line);
	float glow = exp(-max(0.,line)*.32);
	float mark = max(core,.29*glow)*smoothstep(.51,.84,zoom)*pane;
	tint = mix(tint,vec3(1.,.075,.025)+vec3(0.,.11,.055)*core,smoothstep(.03,.25,mark));
	COLOR = vec4(tint,max(alpha,mark));
}
