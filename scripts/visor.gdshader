shader_type canvas_item;
render_mode unshaded;

// The two eye wells share one lens. Horizontal arcs follow the user's
// aspect ratio, while the nearer respirator keeps its physical proportions.
uniform vec2 canvas_size;
uniform sampler2D patina : repeat_enable, filter_linear_mipmap;
uniform vec4 motion; // seal drift x/y, exhalation, available light
uniform vec3 deposits = vec3(0.0);
uniform vec3 residual = vec3(0.0);
uniform sampler2D contact_map : repeat_disable, filter_linear;
uniform bool has_stroke = false;
uniform vec3 overflow_load = vec3(0.0);
uniform float stroke_clock;
uniform float stroke_fade = 1.55;
uniform float moisture = 0.0;
varying vec2 point;

void vertex() {
	point = VERTEX;
}

float ridge(float distance_to_edge, float radius) {
	return 1.0 - smoothstep(0.0, radius, abs(distance_to_edge));
}

// A few broken pad impressions above a broader, dragged patch of fabric.
// Both noise samples follow the arc and stay fixed after the hand lifts.
float glove_trace(vec4 pads, vec4 grip, float x, float y, float speck) {
	vec2 shift = vec2(0.081, 0.032) * grip.a;
	float drag = textureLod(patina, vec2(0.13 * x, 1.65 * y) + shift, 0.0).r;
	float threads = textureLod(patina, vec2(0.38 * x, 9.7 * y + 0.045 * drag) - shift, 1.0).r;
	float gaps = smoothstep(0.32, 0.68, drag + 0.21 * (speck - 0.5));
	float fibres = smoothstep(0.41, 0.77, threads);
	vec4 widths = vec4(0.017, 0.024, 0.013, 0.028) * grip.r * (0.61 + 0.86 * drag);
	vec4 dist = vec4(y + 0.007 * (drag - 0.5)) - pads;
	vec4 pad = 1.0 - smoothstep(vec4(0.0), widths, abs(dist));
	vec4 lip = 1.0 - smoothstep(vec4(0.0), widths * 0.36, abs(dist + widths * 0.72));
	float fingers = dot(pad + 0.74 * lip, vec4(1.0, 0.59, 0.82, 0.47));
	float heel = ridge(y - grip.g * grip.r, 0.045);
	float palm = ridge(y - grip.b - 0.035, 0.094);
	float cloth = (0.84 * heel + palm) * (0.014 + 0.115 * fibres);
	return (0.011 + 0.022 * speck + fingers * (0.084 + 0.042 * fibres) + cloth) * (0.18 + gaps);
}

void fragment() {
	vec2 uv = (point - canvas_size * 0.5) / canvas_size.y;
	vec2 p = uv - motion.xy;
	float span = canvas_size.x / canvas_size.y * 0.5;
	float x = length(vec2(p.x, 0.018));
	float eye = x / span;
	float temple = span - x;
	float arch = abs(eye - 0.49) * 2.0;
	float top = 0.010 + arch * arch * 0.110 + 0.061 * smoothstep(0.84, 1.03, eye);
	float nasal = max(0.0, 1.0 - x / 0.296);
	float nose = 0.154 * nasal * (0.50 + 0.50 * nasal);
	float cheek = 0.059 * smoothstep(0.23, 0.65, eye) - 0.035 * smoothstep(0.64, 0.98, eye);
	float chin = 0.041 + max(nose, cheek) + 0.091 * smoothstep(0.92, 1.06, eye);
	// Occlusion fades completely at ear level where the wraparound glass
	// extends beyond the field of view.
	float upper = p.y + 0.5 - top;
	float lower = 0.5 - p.y - chin;
	float brow = 1.0 - smoothstep(0.0, 0.29, x);
	float centre = 1.0 - smoothstep(0.15, 0.30, x);
	float pad = temple + 0.061 - 0.148 * smoothstep(0.17, 0.47, abs(p.y));
	float d = min(upper, lower);
	float light = motion.w;
	float vig = 1.0 - smoothstep(-0.02, 0.115, min(d, pad));
	vec2 texcoord = uv + vec2(0.624, 0.413);
	float mottling = texture(patina, texcoord * 0.70).r;
	float speck = texture(patina, texcoord * 5.7).r;
	float grain = texture(patina, texcoord * 18.0).r;
	float irregular = (mottling - 0.5) * 0.002 + (grain - 0.5) * 0.001;
	float softness = mix(0.009, 0.019, centre);
	float seal = 1.0 - smoothstep(-softness, softness, d + irregular);
	float flank = 1.0 - smoothstep(-0.032, 0.042, pad);
	float cover = max(seal, flank);
	vec3 lining = vec3(0.0);
	if (cover > 0.0) {
		// Dark woven liner under the crown. The raised lining and the
		// outer shell meet at different depths above the eye sockets.
		float crown = upper + 0.026 + 0.012 * brow;
		float crease = ridge(crown + irregular, 0.014);
		float weave = 0.85 + (mottling - 0.5) * 0.38 + (grain - 0.5) * 0.27;
		float rim = ridge(upper + 0.007, 0.008) * (0.34 + 0.66 * eye);
		vec3 foam = vec3(0.017, 0.019, 0.021) + vec3(0.036, 0.033, 0.029) * crease;
		foam += vec3(0.28, 0.218, 0.149) * rim * light;
		foam += vec3(0.058, 0.053, 0.049) * ridge(upper + 0.017, 0.016);
		// Faceted nose cup with rolled rubber lip, inset seam and inner folds.
		float selvedge = lower + irregular + 0.011;
		float bevel = ridge(selvedge, 0.017);
		float joint = ridge(lower + 0.032, 0.013);
		float facing = 0.78 + 0.16 * sin(11.0 * p.x) + 0.15 * cos(19.0 * x);
		vec3 shell = vec3(0.026, 0.029, 0.033) + vec3(0.30, 0.295, 0.27) * bevel * facing * light;
		shell += vec3(0.13, 0.114, 0.088) * ridge(lower + 0.024, 0.027) * light;
		shell *= 1.0 - 0.70 * joint;
		shell += vec3(0.12, 0.107, 0.091) * ridge(lower + 0.054, 0.014) * light * centre;
		float cap = lower + 0.070 + 0.021 * smoothstep(0.01, 0.21, x);
		float grill = (1.0 - smoothstep(-0.012, 0.012, cap)) * centre;
		float ribs = smoothstep(-0.9, 0.9, cos(224.0 * (x + p.y * 0.2)));
		shell += grill * vec3(0.041, 0.045, 0.047) * ribs;
		shell *= mix(1.0, 0.52, smoothstep(0.022, 0.078, -lower));
		lining = mix(foam, shell, step(lower, upper)) * weave;
	}
	// Sand on the outside and a faint, localised breath bloom on the inside.
	// Keep the focus area optically clear. No background copy or tint there.
	float damp = (1.0 - smoothstep(0.0, 0.10, lower)) * centre * motion.z;
	float dirt = smoothstep(0.42, 0.84, mottling + (speck - 0.5) * 0.6);
	float sand = (0.032 + smoothstep(0.63, 0.82, grain) * 0.48) * dirt * vig;
	float scatter = ridge(d - 0.009, 0.039) * (0.07 + 0.18 * dirt) * light;
	float fog = damp * (0.12 + 0.19 * dirt);
	float reflection = ridge(upper - 0.008, 0.013) * 0.12 * light * mottling;
	float amount = sand + scatter + fog + reflection;
	vec3 glass = (vec3(0.79, 0.656, 0.478) * sand * light + vec3(0.57, 0.65, 0.71) * (scatter + fog) + vec3(0.95, 0.80, 0.57) * reflection);
	// The glove follows an arc across the outer pane. Condensation stays inside.
	vec3 film = deposits + residual;
	float trace = 0.0;
	float bank = 0.0;
	vec3 tint = vec3(0.82, 0.77, 0.66);
	if (has_stroke && abs(uv.x) < span * 0.56 + 0.2 && abs(uv.y) < 0.38) {
		float t = clamp((point.x / canvas_size.x - 0.22) / 0.56, 0.0, 1.0);
		float u = (t * 127.0 + 0.5) / 128.0;
		vec2 path = vec2(0.22 + 0.56 * t, texture(contact_map, vec2(u, 0.375)).r);
		vec2 rel = (point - path * canvas_size) / canvas_size.y;
		// The heel and outer pads trail the centre. Sampling a later column
		// rounds off an interrupted pass without cleaning ahead of the hand.
		float lag = max(0.0, 1.9 * rel.y * rel.y + 0.14 * rel.y + 12.0 * irregular + 0.008 * speck);
		float hit = min(127.5 / 128.0, u + lag / (1.12 * span));
		vec4 lifted = texture(contact_map, vec2(hit, 0.125));
		vec4 line = texture(contact_map, vec2(hit, 0.375));
		vec4 grip = texture(contact_map, vec2(hit, 0.875));
		float edge = mix(0.231, 0.181, smoothstep(-0.075, 0.075, rel.y)) * grip.r;
		float dist = length(rel * vec2(1.34, 1.0)) + 9.0 * irregular;
		float band = 1.0 - smoothstep(edge - 0.029, edge + 0.013, dist);
		vec3 swept = clamp(deposits + overflow_load - lifted.rgb, vec3(0.0), vec3(1.0));
		film = mix(deposits + residual, swept, band);
		float fresh = 1.0 - smoothstep(0.0, stroke_fade, stroke_clock - lifted.a);
		if (fresh * line.g * band > 0.0) {
			vec4 pads = texture(contact_map, vec2(hit, 0.625));
			// Continue along the tangent beyond the two ends of the arc.
			float y = rel.y - abs(rel.x) * (0.14 * PI / (1.12 * span)) + 2.5 * irregular;
			trace = fresh * line.g * band * glove_trace(pads, grip, uv.x, y, speck);
		}
		float sand_load = residual.x + clamp(lifted.r - overflow_load.x, 0.0, 1.0);
		bank = ridge(dist - edge + 0.005, 0.006 + 0.014 * mottling) * sand_load * (0.033 + 0.20 * dirt);
		tint = mix(tint, vec3(0.39,0.11,0.06), line.b);
		tint = mix(tint, vec3(0.20,0.19,0.18), line.a);
	}
	amount += trace + bank;
	glass += (tint * trace + vec3(0.74,0.52,0.31) * bank) * light;
	float dust = film.x * (0.045 + 0.24 * dirt + 0.18 * smoothstep(0.59, 0.79, grain));
	float red = 0.0;
	if (film.y != 0.0) {
		vec2 blot = p + 0.036 * vec2(mottling - 0.5, speck - 0.5);
		float stain = min(length((blot - vec2(-0.49, 0.16)) * vec2(0.7, 1.6)),
			length((blot - vec2(0.30, -0.22)) * vec2(1.3, 0.8)));
		stain = min(stain, length((blot - vec2(-0.08, -0.07)) * vec2(2.4, 2.3)));
		float droplets = 1.0 - smoothstep(0.055, 0.073, stain + (0.50 - mottling) * 0.22);
		droplets += smoothstep(0.84, 0.93, speck) * (1.0 - smoothstep(0.05, 0.31, stain));
		red = film.y * (0.92 * droplets + 0.012 * dirt);
	}
	float soot = film.z * 0.52 * smoothstep(0.60, 0.92, mottling + grain * 0.10) * smoothstep(0.08, 0.52, length(p));
	float edge = max(1.0 - smoothstep(0.04, 0.36, lower), 1.0 - smoothstep(0.02, 0.31, temple));
	float steam = moisture * (0.11 + 0.21 * motion.z + 0.17 * dirt) * edge * smoothstep(0.13, 0.38, length(p));
	amount += dust + red + soot + steam;
	glass += (vec3(0.83, 0.61, 0.39) * dust + vec3(0.32, 0.065, 0.026) * red
		+ vec3(0.058, 0.046, 0.038) * soot + vec3(0.73, 0.78, 0.81) * steam) * light;
	float shadow = 0.33 * vig + 0.19 * (1.0 - smoothstep(0.0, 0.112, temple));
	float alpha = clamp(shadow + amount, 0.0, 1.0);
	vec3 result = mix(glass, lining, cover);
	COLOR = vec4(result / max(mix(alpha, 1.0, cover), 0.001), mix(alpha, 1.0, cover));
}
