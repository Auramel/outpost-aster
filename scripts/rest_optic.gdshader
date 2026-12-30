shader_type canvas_item;

uniform sampler2D housing : filter_linear, repeat_disable;
uniform sampler2D scene : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform float zoom;
uniform vec2 kick;

float rounded(vec2 p, vec2 half_size, float corner) {
	vec2 d = abs(p)-half_size+corner;
	return length(max(d,vec2(0.)))+min(max(d.x,d.y),0.)-corner;
}

float segment(vec2 p,vec2 a,vec2 b) {
	vec2 ab = b-a;
	return length(p-a-ab*clamp(dot(p-a,ab)/dot(ab,ab),0.,1.));
}

void fragment() {
	float h = 1./SCREEN_PIXEL_SIZE.y;
	float settle = smoothstep(.12,1.,zoom);
	vec2 aim = (UV-.5)/SCREEN_PIXEL_SIZE*(800./h);
	vec2 p = (aim-vec2(116.,73.)*(1.-settle)+kick*800.)/mix(.4,1.,settle);
	vec2 uv = (p+vec2(500.,400.))/vec2(1000.,800.);
	float aa = max(.67,510./h);

	// Project the supplied housing around the live sight picture.
	vec2 q = vec2(abs(p.x+5.),p.y);
	float barrel = length(vec2((p.x+5.)*.938,p.y*1.14))-279.;
	float block = rounded(vec2(q.x,q.y+2.),vec2(229.,246.),49.);
	float screws = length(vec2(q.x-196.,abs(q.y)-199.))-45.;
	float dial = rounded(p-vec2(0.,-232.),vec2(96.,79.),23.);
	float side = rounded(p-vec2(227.,18.),vec2(77.,111.),29.);
	float base = max(abs(p.x)-117.-.17*(p.y-240.),218.-p.y);
	float shell = min(min(min(barrel,block),min(screws,dial)),min(side,base));
	float r = length(p);
	float edge = max(shell,165.-r);
	float metal = 1.-smoothstep(-aa,aa,edge);
	vec3 steel = texture(housing,uv).rgb;
	steel = pow(steel,vec3(.73))*vec3(.59,.78,.9)+vec3(.012,.017,.024);
	steel += vec3(.11,.12,.14)*exp(-abs(edge)*.23);
	steel += vec3(.044,.052,.059)*exp(-abs(r-177.)*.27);
	steel += vec3(.026,.029,.03)*exp(-abs(screws+9.)*.45);

	vec3 world = textureLod(scene,SCREEN_UV,0.).rgb;
	vec3 peripheral = textureLod(scene,SCREEN_UV,2.1).rgb*.78;
	float shade = .06+.53*smoothstep(121.,167.,r);
	vec3 glass = mix(world,vec3(.025,.046,.054),shade);
	vec3 color = mix(mix(glass,peripheral,smoothstep(167.,171.,r)),steel,metal);

	float x = abs(aim.x);
	float y = aim.y;
	float hair = max(abs(y+2.)-.73,max(32.-x,x-125.));
	float hash = max(abs(x-53.-24.*clamp(round((x-53.)/24.),0.,2.))-.73,abs(y+2.)-8.);
	float lower = max(x-.78,max(20.-y,y-118.));
	float tick = max(abs(y-61.-28.*clamp(round((y-61.)/28.),0.,2.))-.78,x-6.5);
	vec2 six = aim-vec2(14.,61.);
	float digit = min(abs(length(six-vec2(0.,2.))-3.),segment(six,vec2(-3.,2.),vec2(-2.,-4.)));
	digit = min(digit,segment(six,vec2(-2.,-4.),vec2(2.,-5.)))-.72;
	float ink = min(min(hair,hash),min(lower,min(tick,digit)));
	float chevron = segment(vec2(x,y),vec2(0.,0.),vec2(5.5,8.5))-1.21;
	float reveal = smoothstep(.46,.79,zoom)*(1.-smoothstep(157.,165.,r));
	color = mix(color,vec3(.013,.009,.006),reveal*(1.-smoothstep(-aa,aa,ink)));
	color = mix(color,vec3(1.,.055,.019),reveal*.52*exp(-max(0.,chevron)*.22));
	color = mix(color,vec3(1.,.135,.045),reveal*(1.-smoothstep(-aa,aa,chevron)));
	COLOR = vec4(color,1.);
}
