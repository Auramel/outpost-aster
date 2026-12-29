	// The first contact on a crest may be too steep to stand on. A full
	// capsule may still slide down its outer face. Never climb a steep face
	// or skip the horizontal sweep, even with a clear landing below.
	bool pocket_step(PhysicsDirectSpaceState3D *space, int i, Vector3 at, Vector3 motion, Vector3 &result, real_t lift) {
		const Vector3 vertical(0,1,0);
		const auto &q = role_capsule(i) == STANDARD ? capsule : body_probe(i).hull;
		const real_t depth = lift + 2.4f;
		auto pose = body_pose(i, at + motion + vertical * lift);
		q->set_transform(pose);
		q->set_motion(Vector3());
		if (!space->intersect_shape(q, 1).is_empty()) return false;
		q->set_motion(-vertical * depth);
		const auto down = space->cast_motion(q);
		q->set_motion(Vector3());
		if (down.size() < 2 || down[0] >= 1) return false;
		pose.origin -= vertical * (depth * down[1] + SEAT_DEPTH);
		q->set_transform(pose);
		const Dictionary rest = space->get_rest_info(q);
		if (rest.is_empty()) return false;
		const Vector3 normal = rest["normal"];
		const real_t rise = lift - depth * down[0];
		if (normal.y < .707107f && (normal.y <= 0 || rise >= 0 || motion.dot(normal) <= 0)) return false;
		const Vector3 step = motion + vertical * MAX(-6.2f / 60.f, rise);
		q->set_transform(body_pose(i, at + vertical * .002f));
		q->set_motion(step);
		auto sweep = space->cast_motion(q);
		if (rise < 0 && sweep.size() >= 2 && sweep[0] < 1) {
			// A straight descent can clip a crest. Try clearing the rim
			// before the downward sweep validated above.
			q->set_motion(motion);
			sweep = space->cast_motion(q);
		}
		q->set_motion(Vector3());
		if (sweep.size() < 2 || sweep[0] < 1) return false;
		walkers[i].up = normal;
		result = at + step;
		return true;
	}

	// Verify a run of short steps. Jumping straight to a point ahead
	// can miss the notch between two opposing steep faces.
	bool pocket_lane(PhysicsDirectSpaceState3D *space, int i, Vector3 start, Vector3 heading, int count) {
		const Vector3 up = walkers[i].up;
		bool clear = true;
		for (int k = 0; k < count; ++k) {
			Vector3 next;
			const Vector3 motion = heading * .10f;
			if (!pocket_step(space, i, start, motion, next, STEP_LIFT) && !pocket_step(space, i, start, motion, next, .015f)) {
				clear = false;
				break;
			}
			start = next;
		}
		walkers[i].up = up;
		return clear;
	}

	bool open_origin(PhysicsDirectSpaceState3D *space, int i, Vector3 at) {
		for (int k = 0; k < 8; ++k) {
			const real_t angle = k * Math_PI / 4;
			if (pocket_lane(space, i, at, Vector3(Math::cos(angle), 0, Math::sin(angle)), 4)) return true;
		}
		return false;
	}

	// Where a formation slot intersects an outcrop, the very closest
	// walkable seat may be an isolated ledge. Find an open seat during
	// initial placement only, before any movement or attacks.
	void open_seat(PhysicsDirectSpaceState3D *space, int i, Vector3 origin, Vector3 &at) {
		if (origin == at || open_origin(space, i, at)) return;
		const real_t lift = 3 * STANDARD.y;
		real_t best = INFINITY;
		Vector3 result = at, support = walkers[i].up;
		for (int ring = 1; ring <= 4; ++ring) {
			const real_t reach = ring * STANDARD.x;
			if (reach * reach >= best) break;
			for (int k = 0; k < 8; ++k) {
				const real_t angle = k * Math_PI / 4;
				Vector3 test = origin + Vector3(reach * Math::cos(angle), lift, reach * Math::sin(angle)), up;
				if (!recovery_support(space, test, up, lift + STANDARD.y)) continue;
				const real_t d = test.distance_squared_to(origin);
				Vector3 sand = test, axis;
				if (d >= best || !floor.march_floor(sand, axis) || test.y < sand.y - .01f || !open_origin(space, i, test)) continue;
				best = d;
				result = test;
				support = up;
			}
		}
		at = result;
		walkers[i].up = support;
	}

	bool downhill_step(PhysicsDirectSpaceState3D *space, int i, Vector3 at, Vector3 motion, Vector3 &end) {
		const Vector3 up = walkers[i].up;
		if (!pocket_step(space, i, at, motion, end, STEP_LIFT)) return false;
		if (walkers[i].up.y >= .707107f || pocket_lane(space, i, end, motion.normalized(), 2)) return true;
		walkers[i].up = up;
		return false;
	}

	// Successful zero-length steps against a shield and alternating steps
	// across a notch both defeat a counter of failed casts. Measure net
	// travel over a window, relative to the actual (possibly wounded) gait.
	bool blocked_march(Route &r, Vector3 at, real_t stride) const {
		Pocket &s = r.slide;
		if (s.check <= tick) {
			const bool blocked = s.check && flat(s.anchor - at).length_squared() < s.traveled * s.traveled * .04f;
			s.check = tick + 30;
			s.anchor = at;
			s.traveled = 0;
			if (blocked) {
				s.distance = 0;
				s.retry = tick;
				return true;
			}
			if (s.distance <= 0) s.attempt = 0;
		}
		s.traveled += stride;
		return s.attempt && s.distance == 0 && tick >= s.retry;
	}

	// Keep the chosen side until the shell is clear of the pocket. Each
	// step, including the first one, respects both heavy shells and Jolt.
	bool escape_pocket(PhysicsDirectSpaceState3D *space, int i, Vector3 at, Vector3 direction, real_t stride, Vector3 &result) {
		Route &r = routes[i];
		Pocket &s = r.slide;
		if (stride <= .00001f || tick < s.retry) return false;
		const Vector3 forward = flat(goals[i] - at).normalized();
		const Vector3 side = forward.cross(Vector3(0,1,0));
		int sign = s.attempt ? (s.heading.dot(side) < 0 ? -1 : 1) : (direction.dot(side) < -.001f ? -1 : 1);
		if (s.attempt && s.attempt % 4 == 0) sign = -sign;
		const real_t offset = real_t((s.attempt++ * 5) % 8) * .25f;
		const Vector3 up = walkers[i].up;
		auto try_walk = [&](Vector3 heading, real_t length) {
			const Vector3 motion = shield_motion(i, at, heading * length).limit_length(length);
			if (motion.dot(heading) < .45f * length) return false;
			// A single valid sample in a slot may admit only the reverse
			// step. Verify a corridor ahead before committing the heading.
			const int look = s.attempt % 3 ? 5 : 2;
			Vector3 first;
			if (!pocket_step(space, i, at, motion, first, STEP_LIFT) && !pocket_step(space, i, at, motion, first, .015f)) return false;
			const Vector3 seat = walkers[i].up;
			const bool clear = pocket_lane(space, i, first, heading, look);
			walkers[i].up = clear ? seat : up;
			if (!clear) return false;
			result = first;
			s.heading = heading;
			s.distance = 2.4f + role_capsule(i).x;
			s.retry = tick + 4;
			r.current = r.count = 0;
			r.stuck = 0;
			walkers[i].next = tick;
			return true;
		};
		for (int turn : {sign, -sign}) {
			for (int k : {6, 8, 10, 12, 14, 16, 4, 2}) {
				const real_t angle = (k - offset) * Math_PI / 16;
				const Vector3 heading = forward * Math::cos(angle) + side * (turn * Math::sin(angle));
				if (try_walk(heading, stride)) return true;
			}
		}
		if (!s.retreat.is_zero_approx() && try_walk(s.retreat.normalized(), MIN(s.retreat.length(), stride))) return true;
		s.distance = 0;
		s.retry = tick + 9;
		return false;
	}
