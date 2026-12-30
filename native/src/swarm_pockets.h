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
		if (rise > 0 && sweep.size() >= 2 && sweep[0] < 1) {
			// A convex seam can intercept the diagonal between two
			// walkable slopes. Sweep the rise and tread separately.
			q->set_motion(vertical * rise);
			sweep = space->cast_motion(q);
			if (sweep.size() >= 2 && sweep[0] >= 1) {
				q->set_transform(body_pose(i, at + vertical * (rise + .002f)));
				q->set_motion(motion);
				sweep = space->cast_motion(q);
			}
		}
		q->set_motion(Vector3());
		if (sweep.size() < 2 || sweep[0] < 1) return false;
		walkers[i].up = normal;
		result = at + step;
		return true;
	}

	// Verify a run of short steps. Jumping straight to a point ahead
	// can miss the notch between two opposing steep faces.
	bool pocket_lane(PhysicsDirectSpaceState3D *space, int i, Vector3 start, Vector3 heading, int count, bool occupied = false, real_t spacing = .10f) {
		const Vector3 up = walkers[i].up;
		bool clear = true;
		for (int k = 0; k < count; ++k) {
			Vector3 next;
			const Vector3 motion = heading * spacing;
			if (!pocket_step(space, i, start, motion, next, STEP_LIFT) && !pocket_step(space, i, start, motion, next, .015f)) {
				clear = false;
				break;
			}
			if (occupied && !density_clear(i,next)) {
				clear = false;
				break;
			}
			start = next;
		}
		walkers[i].up = up;
		return clear;
	}

	// A supporting contact can change at a seam within one long
	// probe. Repeat using the actual short gait of a walking shell.
	bool pocket_descent(PhysicsDirectSpaceState3D *space, int i, Vector3 start, Vector3 direction, real_t stride) {
		return pocket_lane(space,i,start,direction,2,true) ||
				pocket_lane(space,i,start,direction,2,true,CLAMP(stride,.025f,.06f));
	}

	bool open_origin(PhysicsDirectSpaceState3D *space, int i, Vector3 at) {
		for (int k = 0; k < 8; ++k) {
			const real_t angle = k * Math_PI / 4;
			if (pocket_lane(space,i,at,Vector3(Math::cos(angle),0,Math::sin(angle)),4)) return true;
		}
		return false;
	}

	// Only a displaced birth may pick a different initial bearing.
	// Keep the full longitudinal hull at its actual yaw for the first
	// four steps, and check the lane at the radius of this species.
	bool open_bearing(PhysicsDirectSpaceState3D *space, int i, Vector3 at, bool rock, Vector3 &bearing) {
		const Vector3 up(0,1,0);
		const Vector4 shape = role_capsule(i);
		// A lateral opening less than a rank deep is liable to close
		// as soon as the next row is seated. For a rank displaced by
		// rock require a route towards the front past two full shells.
		const real_t length = rock ? MAX(2.6f,shape.y + shape.x) : MAX(1.25f,shape.y * .5f + .35f);
		Vector3 toward = flat(goals[i]-at).normalized();
		if (toward.is_zero_approx()) toward = Vector3(0,0,-1);
		const Vector3 side = toward.cross(up);
		for (int k : {0,1,-1,2,-2}) {
			if (rock && (free_formation(i) ? k != 0 : std::abs(k) > 1)) break;
			const real_t angle = k * Math_PI / 4;
			const Vector3 heading = toward * Math::cos(angle) + side * Math::sin(angle);
			if (!density_clear(i,at + heading * .18f) ||
					!lanes_clear(space,at,at+heading*length,shape.x) ||
					!pocket_lane(space,i,at,heading,4,true)) continue;
			bearing = k ? heading : Vector3();
			return true;
		}
		return false;
	}

	// Beside an outcrop, do not descend into a slit with no usable
	// continuation or retreat. Check the real gait, not just a point
	// at the opposite end of the gap. A lateral exit is valid too.
	bool pocket_open(PhysicsDirectSpaceState3D *space, int i, Vector3 at, Vector3 heading, real_t stride) {
		const real_t step = CLAMP(stride,.04f,.065f);
		if (pocket_lane(space,i,at,heading,5,false,step) ||
				pocket_lane(space,i,at,-heading,5,false,step)) return true;
		const Vector3 side(-heading.z,0,heading.x);
		for (int k : {2,-2,1,-1,3,-3}) {
			const real_t angle = k * Math_PI / 4;
			const Vector3 along = heading * Math::cos(angle) + side * Math::sin(angle);
			if (pocket_lane(space,i,at,along,5,false,step)) return true;
		}
		return false;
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
		const Vector3 destination = r.stage == INCOMING ? goals[i] : walkers[i].destination;
		const Vector3 forward = flat(destination - at).normalized();
		const Vector3 side = forward.cross(Vector3(0,1,0));
		int sign = s.attempt ? (s.heading.dot(side) < 0 ? -1 : 1) : (direction.dot(side) < -.001f ? -1 : 1);
		const Vector3 rim = density_edge(i,at);
		if (!rim.is_zero_approx()) sign = side.dot(rim) > 0 ? -1 : 1;
		else if (s.attempt && s.attempt % 4 == 0) sign = -sign;
		const real_t offset = real_t((s.attempt++ * 5) % 8) * .25f;
		const Vector3 up = walkers[i].up;
		auto try_walk = [&](Vector3 heading, real_t length) {
			if (heading.dot(rim) > .25f) return false;
			const Vector3 motion = density_motion(i, at, heading * length).limit_length(length);
			if (motion.dot(heading) < .45f * length) return false;
			if (!ground_nearby.empty() && !density_clear(i, at + heading * (s.attempt > 3 ? .12f : .25f))) return false;
			// A single valid sample in a slot may admit only the reverse
			// step. Verify a corridor ahead before committing the heading.
			const int look = s.attempt % 3 ? 5 : 2;
			Vector3 first;
			if (!pocket_step(space, i, at, motion, first, STEP_LIFT) &&
					!pocket_step(space, i, at, motion, first, .015f) &&
					(s.attempt < 3 || !pocket_step(space, i, at, motion, first, .002f))) return false;
			const Vector3 seat = walkers[i].up;
			const Vector3 actual = motion.normalized();
			const bool clear = density_clear(i,first) &&
					(pocket_lane(space,i,first,heading,look) ||
						(s.attempt >= 2 && pocket_lane(space,i,first,actual,look,false,MIN(length,.06f)))) &&
					(seat.y >= .707107f || pocket_descent(space,i,first,actual,length));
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
		if (s.contact > tick) {
			const Vector3 tangent = forward.slide(s.barrier);
			if (tangent.length_squared() > .0025f) {
				const Vector3 along = (tangent.normalized() + s.barrier * .05f).normalized();
				if (try_walk(along,stride)) {
					s.distance = CLAMP((destination-at).dot(along), .45f, s.distance);
					return true;
				}
			}
		}
		for (int turn : {sign, -sign}) {
			for (int k : {6, 8, 10, 12, 14, 16, 4, 2}) {
				const real_t angle = (k - offset) * Math_PI / 16;
				const Vector3 heading = forward * Math::cos(angle) + side * (turn * Math::sin(angle));
				if (try_walk(heading, stride)) return true;
			}
		}
		// In a notch the preceding contact can be the only reachable
		// pose. A required half-metre run would reject even this first
		// reverse step. Validate it anew against bodies, floor and sweep.
		if (!s.retreat.is_zero_approx()) {
			const Vector3 motion = s.retreat.limit_length(stride);
			Vector3 end;
			if (density_clear(i,at+motion) &&
					(pocket_step(space,i,at,motion,end,STEP_LIFT) || pocket_step(space,i,at,motion,end,.015f)) &&
					density_clear(i,end)) {
				result = end;
				s.heading = motion.normalized();
				s.distance = .56f;
				s.retry = tick + 3;
				r.current = r.count = 0;
				walkers[i].next = tick;
				return true;
			}
			walkers[i].up = up;
		}
		// In a narrow notch neither a full stride nor the straight
		// corridor beyond it may fit. Find an intermediate support
		// before turning again. No accepted step can exceed the gait.
		if (s.attempt >= 3 && s.attempt % 3 == 0) {
			const real_t length = MIN(stride, .025f);
			for (int k = 0; k < 16; ++k) {
				const real_t angle = (2 * k + offset) * Math_PI / 16;
				const Vector3 heading = forward * Math::cos(angle) + side * (sign * Math::sin(angle));
				const Vector3 motion = heading * length;
				if (heading.dot(rim) > .25f || !density_clear(i,at + motion)) continue;
				Vector3 end;
				if (!pocket_step(space,i,at,motion,end,STEP_LIFT) &&
						!pocket_step(space,i,at,motion,end,.015f) && !pocket_step(space,i,at,motion,end,.002f)) continue;
				if (density_clear(i,end)) {
					result = end;
					s.heading = heading;
					s.distance = .24f;
					s.retry = tick + 2;
					r.current = r.count = 0;
					walkers[i].next = tick;
					return true;
				}
				walkers[i].up = up;
			}
		}
		s.distance = 0;
		s.retry = tick + 9;
		return false;
	}
