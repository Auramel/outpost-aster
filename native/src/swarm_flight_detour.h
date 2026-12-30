// The forward ray handles an ordinary wall. A blocked capsule beneath a
// ledge, a rider below it, or a tight knot of aircraft can still stop the
// climb. Probe a small fan only after observing a real lack of progress.
	Vector3 flight_exit(PhysicsDirectSpaceState3D *space, int i, Vector3 goal) {
		Flight &f = flights[i];
		const Vector3 at = points[i], up(0,1,0);
		const int held = has_load(i) ? resolve(f.passenger) : -1;
		Vector3 back = flat(at - goal).normalized();
		if (back.is_zero_approx()) back = Basis(up, walkers[i].yaw).get_column(2);
		const Vector3 side = back.cross(up) * f.turn_side;
		const Vector3 steps[] = {up, up + side, up - side, up + back, side, -side,
				back + side, back - side, back, -up, side - up, -side - up};
		Vector3 best = at;
		real_t score = 0;
		for (Vector3 step : steps) {
			Vector3 motion = step.normalized() * air_spacing;
			AirContact contact;
			cast_air_hull(space, i, at, motion, contact);
			if (held >= 0) cast_air_hull(space, held, passenger_position(i, at), motion, contact);
			if (contact.fraction < .20f) continue;
			motion *= contact.fraction;
			real_t space_ahead = 1;
			air_neighbors(i, [&](int j) {
				if (!ids[j] || space_ahead <= 0) return;
				const auto &a = air_shapes[i], &b = air_shapes[j];
				Vector3 normal;
				if (flight_gap(a, b, motion * .25f, normal) < 0 ||
						flight_gap(a, b, motion * .6f, normal) < 0) {
					space_ahead = 0;
					return;
				}
				space_ahead = MIN(space_ahead, flight_gap(a, b, motion, normal));
			});
			const real_t value = contact.fraction * (1.f + .18f * step.y) * (.25f + MAX(0.f, space_ahead));
			if (value > score) {
				best = at + motion;
				score = value;
			}
			if (value >= 1.18f) break;
		}
		return best;
	}

	bool bypass_blockage(PhysicsDirectSpaceState3D *space, int i, Vector3 &goal) {
		Flight &f = flights[i];
		const Vector3 at = points[i];
		if ((f.mode != FLY && f.mode != PICKUP && f.mode != DELIVERY) || f.queue > 0) {
			f.sampled_at = -1;
			f.bypass_until = 0;
			return false;
		}
		if (f.bypass_until > f.clock && at.distance_squared_to(f.bypass) > .16f) {
			goal = f.bypass;
			return true;
		}
		if (f.clock - f.sampled_at < .41) return false;
		const bool stalled = f.sampled_at >= 0 && f.clock - f.sampled_at < .5 &&
				at.distance_squared_to(f.anchor) < .04f && at.distance_squared_to(goal) > 1;
		f.sampled_at = f.clock;
		f.anchor = at;
		if (!stalled) return false;
		f.bypass = flight_exit(space, i, goal);
		if (f.bypass == at) return false;
		f.bypass_until = f.clock + .76;
		goal = f.bypass;
		return true;
	}

	// A clear world ray alone is insufficient if another, closer attacker
	// already occupies the dive path. Reuse the normal orbit while waiting
	// for a clear line. No cap is imposed on attacks against structures.
	bool dive_obstructed(int i, Vector3 path) const {
		const Flight &f = flights[i];
		if (!f.neighbors) return false;
		const real_t reach = MIN(path.length(), air_spacing);
		const Vector3 direction = path.normalized();
		bool blocked = false;
		air_neighbors(i, [&](int j) {
			if (blocked || !ids[j] || flights[j].victim != f.victim) return;
			const Vector3 ahead = hit_center(j) - hit_center(i);
			const real_t distance = ahead.dot(direction);
			if (distance <= 0 || distance > reach) return;
			const real_t radius = pair_spacing(i,j) * .5f;
			blocked = (ahead - direction * distance).length_squared() < radius * radius;
		});
		return blocked;
	}
