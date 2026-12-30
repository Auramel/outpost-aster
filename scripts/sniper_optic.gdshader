shader_type canvas_item;

uniform float zoom;
uniform float kick;

float stroke(float d,float width) {
	return 1.-smoothstep(width-.55,width+.55,d);
}

void fragment() {
	vec2 pixel = (UV-.5)/SCREEN_PIXEL_SIZE;
	float h = 1./max(SCREEN_PIXEL_SIZE.x,SCREEN_PIXEL_SIZE.y);
	float radius = h*mix(.19,.458,smoothstep(.13,1.,zoom));
	vec2 lens = (pixel+vec2(0.,kick*h*.75))/radius;
	float r = length(lens);
	float edge = smoothstep(.986,1.008,r);
	float shadow = .02+.55*smoothstep(.715,1.,r);
	vec3 glass = vec3(.055,.041,.028);
	float light = smoothstep(.06,.98,lens.y)*smoothstep(1.025,1.29,r);
	vec3 rim = vec3(.044,.045,.045)+vec3(.126,.157,.171)*light;
	rim *= 1.-.52*exp(-abs(r-1.027)*36.);
	vec3 color = mix(glass,rim,edge);
	float alpha = mix(shadow,1.,edge);
	alpha = mix(.85,alpha,smoothstep(.13,.5,zoom))*smoothstep(0.,.19,zoom);

	vec2 p = abs(pixel);
	float along = max(p.x,p.y);
	float across = min(p.x,p.y);
	float pitch = radius*.076;
	float bead = abs(along-clamp(round(along/pitch),1.,4.)*pitch);
	float dot_mask = stroke(length(vec2(bead*.66,across)),max(1.22,h*.00257));
	float width = mix(max(.51,h*.00068),max(1.28,h*.00272),smoothstep(.38,.397,along/radius));
	float ink = max(stroke(across,width),dot_mask)*smoothstep(.21,.65,zoom)*(1.-edge);
	color = mix(color,vec3(.051,.031,.023),ink);
	COLOR = vec4(color,max(alpha,ink));
}
