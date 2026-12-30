// One tail shot per attack pass. Loss of the tail cancels the wind-up
// immediately. Use the same moving-target lead as the ground quill.
	bool fly_needle(PhysicsDirectSpaceState3D *space, int i, const RoleTarget &t, Vector3 point, double delta) {
		Walker &w = walkers[i];
		Flight &f = flights[i];
		if (w.tail_disabled || f.spent) {
			if (f.mode == NEEDLE) f.mode = FLY;
			return false;
		}
		if (f.mode != FLY && f.mode != NEEDLE) return false;
		const auto &s = air_specs[K_FLYER];
		const Vector3 head = hit_center(i), d = point - head;
		if (f.mode == FLY && flat(d).length_squared() <= s.dive_range * s.dive_range) return false;
		if (d.length_squared() > s.needle_range * s.needle_range || !reachable(space, head, point, t)) {
			f.mode = FLY;
			return false;
		}
		if (f.mode != NEEDLE) {
			f.mode = NEEDLE;
			f.left = s.needle_aim;
		}
		w.velocity = Vector3();
		hover_turn(space, i, d, delta);
		if (f.left > 0) return true;
		const Vector3 origin = needle_socket(i);
		if (origin.is_finite()) {
			point += t.velocity * (origin.distance_to(point) * .70f / role_types[K_FLYER].quill_speed);
			if (reachable(space, origin, point, t)) {
				role_event(i, "quill", origin, point, t.id);
				w.strike_left = layout[1].y;
				++flight_counts.needles;
			}
		}
		f.spent = true;
		f.mode = FLY;
		return true;
	}
