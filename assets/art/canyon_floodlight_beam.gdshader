shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, cull_front, fog_disabled;

uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec3 beam_tint : source_color = vec3(0.50, 0.66, 0.82);
uniform vec3 beam_origin;
uniform vec3 beam_axis;
uniform float beam_length = 20.0;
uniform float tip_radius = 0.16;
uniform float spread = 0.25;
uniform float scattering = 0.06;
uniform float draw_distance = 145.0;

// The emitter and camera are constant across a draw. Rotate the cone once
// per vertex so the fragment ray can stay in view space.
varying flat vec4 axis_and_height;
varying flat vec4 radial_and_c;

void vertex() {
	vec3 origin = CAMERA_POSITION_WORLD - beam_origin;
	float axial = dot(origin, beam_axis);
	vec3 radial = origin - beam_axis * axial;
	float radius = tip_radius + spread * axial;
	axis_and_height = vec4(mat3(VIEW_MATRIX) * beam_axis, axial);
	radial_and_c = vec4(mat3(VIEW_MATRIX) * radial, dot(radial, radial) - radius * radius);
}

void fragment() {
	vec3 ray = normalize(VERTEX);
	float axial_origin = axis_and_height.w;
	float axial_step = dot(ray, axis_and_height.xyz);
	float depth = texture(scene_depth, SCREEN_UV).r;
	float near_hit = 0.0;
	float far_hit;
	if (PROJECTION_MATRIX[3].w == 0.0) {
		// In perspective the inverse projection returns z = -1 before
		// division by w. Convert axial scene depth to distance along the ray.
		float w = INV_PROJECTION_MATRIX[2].w * depth + INV_PROJECTION_MATRIX[3].w;
		far_hit = min(draw_distance, 1.0 / (max(w, 0.00001) * -ray.z));
	} else {
		// Preserve the original reconstruction for orthographic views.
		vec4 solid = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
		far_hit = min(draw_distance, length(solid.xyz / max(solid.w, 0.00001)));
	}
	// Intersect the interval between the lamp and the end of the beam first.
	if (abs(axial_step) > 0.00001) {
		float first = -axial_origin / axial_step;
		float last = (beam_length - axial_origin) / axial_step;
		near_hit = max(near_hit, min(first, last));
		far_hit = min(far_hit, max(first, last));
	} else if (axial_origin < 0.0 || axial_origin > beam_length) {
		discard;
	}
	if (far_hit <= near_hit) {
		discard;
	}
	vec3 radial_origin = radial_and_c.xyz;
	vec3 radial_step = ray - axis_and_height.xyz * axial_step;
	// The ray is in the shaft wherever radial distance is below its growing radius.
	float r = tip_radius + spread * axial_origin;
	float r_step = spread * axial_step;
	float a = dot(radial_step, radial_step) - r_step * r_step;
	float b = dot(radial_origin, radial_step) - r * r_step;
	float c = radial_and_c.w;
	if (abs(a) < 0.00001) {
		if (b > 0.00001) {
			far_hit = min(far_hit, -c / (2.0 * b));
		} else if (b < -0.00001) {
			near_hit = max(near_hit, -c / (2.0 * b));
		} else if (c > 0.0) {
			discard;
		}
	} else {
		float discriminant = b * b - a * c;
		if (discriminant >= 0.0) {
			float d = sqrt(discriminant);
			float first = (-b - d) / a;
			float last = (-b + d) / a;
			float edge_near = min(first, last);
			float edge_far = max(first, last);
			if (a > 0.0) {
				near_hit = max(near_hit, edge_near);
				far_hit = min(far_hit, edge_far);
			} else {
				float near_interval = min(far_hit, edge_near) - near_hit;
				float far_interval = far_hit - max(near_hit, edge_far);
				if (near_interval > far_interval) {
					far_hit = min(far_hit, edge_near);
				} else {
					near_hit = max(near_hit, edge_far);
				}
			}
		} else if (a > 0.0) {
			discard;
		}
	}
	float thickness = far_hit - near_hit;
	if (thickness <= 0.0) {
		discard;
	}
	float midpoint = (near_hit + far_hit) * 0.5;
	float axial_at = clamp(axial_origin + axial_step * midpoint, 0.0, beam_length);
	float radius = tip_radius + spread * axial_at;
	float radial_at = length(radial_origin + radial_step * midpoint) / max(0.01, radius);
	float core = 1.0 - smoothstep(0.12, 1.0, radial_at);
	float incident = (1.0 - exp(-thickness * 0.22 / max(0.4, radius))) * core;
	float progress = axial_at / beam_length;
	float reach = smoothstep(0.0, 0.065, progress) * (1.0 - smoothstep(0.15, 0.88, progress));
	float visibility = 1.0 - smoothstep(draw_distance * 0.6, draw_distance, midpoint);
	ALBEDO = beam_tint;
	ALPHA = scattering * incident * reach * visibility;
}
