shader_type canvas_item;
render_mode unshaded;

uniform sampler2D scene : hint_screen_texture, repeat_disable, filter_nearest;

void fragment() {
	vec3 pixel = textureLod(scene, SCREEN_UV, 0.0).rgb;
	float light = dot(pixel, vec3(0.2126, 0.7152, 0.0722));
	vec3 cold = mix(vec3(0.012, 0.029, 0.055), vec3(0.48, 0.62, 0.71), pow(light, 0.67));
	float strength = smoothstep(0.075, 0.23, min(pixel.r, pixel.b) - pixel.g);
	float heat = smoothstep(0.14, 0.69, pixel.g);
	vec3 hot = mix(vec3(1.0, 0.26, 0.045), vec3(1.0, 0.98, 0.83), heat);
	COLOR = vec4(mix(cold, hot, strength), 1.0);
}
