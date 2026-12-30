// Cache world-space axes for the current tick. A loaded carrier has two
// capsules. Always move both together, even across a turn or a narrow gap.
	struct FlightBody {
		BodyAxis hull, cargo;
		real_t reach;
		bool loaded;
	};
	std::vector<FlightBody> air_shapes;

	FlightBody flight_body(int i, Vector3 at) const {
		const Vector4 shape = role_capsule(i);
		FlightBody body{body_axis(i, at), {}, shape.y * .5f + std::abs(shape.w), has_load(i)};
		if (body.loaded) body.cargo = body_axis(resolve(flights[i].passenger), passenger_position(i, at));
		return body;
	}

	real_t pair_spacing(int i, int j) const {
		const auto &a = air_shapes[i], &b = air_shapes[j];
		// Respect the original 2.6 m minimum. Give long hulls room to
		// rotate before touching nose to tail.
		return MAX(air_spacing, a.reach + b.reach + (a.hull.radius + b.hull.radius) * .5f);
	}

	static real_t flight_gap(const FlightBody &a, const FlightBody &b, Vector3 offset, Vector3 &direction) {
		real_t closest = INFINITY;
		auto gap = [&](BodyAxis body, const BodyAxis &other) {
			body.center += offset;
			const Vector3 d = body_separation(body, other);
			const real_t length = d.length();
			const real_t clearance = length - body.radius - other.radius;
			if (clearance < closest) {
				closest = clearance;
				direction = length > 1e-5f ? d / length : (body.center - other.center).normalized();
			}
		};
		gap(a.hull, b.hull);
		if (b.loaded) gap(a.hull, b.cargo);
		if (a.loaded) {
			gap(a.cargo, b.hull);
			if (b.loaded) gap(a.cargo, b.cargo);
		}
		return closest;
	}

	Vector3 separate_hulls(int i, Vector3 motion, real_t old_yaw) {
		Flight &f = flights[i];
		nearby_air.clear();
		if (f.mode == LAUNCH) return motion;
		const Vector3 at = points[i];
		air_neighbors(i, [&](int j) {
			if (!ids[j]) return;
			const auto &a = air_shapes[i], &b = air_shapes[j];
			const real_t reach = a.reach + b.reach + .55f;
			if ((at - points[j]).length_squared() < reach*reach) nearby_air.push_back(j);
		});
		if (nearby_air.empty()) return motion;
		Walker &w = walkers[i];
		FlightBody pose = flight_body(i, at);
		Vector3 normal;
		if (old_yaw != w.yaw) {
			for (int j : nearby_air) {
				if (flight_gap(pose, air_shapes[j], Vector3(), normal) >= 0) continue;
				w.yaw = old_yaw;
				pose = air_shapes[i];
				break;
			}
		}

		// Project the inward motion onto each contact plane. Recheck the
		// result after sliding around a second hull. Bound recovery from an
		// existing overlap instead of ejecting either fighter in one frame.
		const real_t budget = motion.length() + .04f;
		for (int pass = 0; pass < 4; ++pass) {
			bool clear = true;
			for (int j : nearby_air) {
				++flight_counts.probes;
				const real_t gap = flight_gap(pose, air_shapes[j], motion, normal);
				if (gap >= 0) continue;
				clear = false;
				if (normal.is_zero_approx()) normal = i < j ? Vector3(1,0,0) : Vector3(-1,0,0);
				const real_t push = MIN(.002f - gap, .04f + MAX(0.f, -motion.dot(normal)));
				motion = (motion + normal * push).limit_length(budget);
			}
			if (clear) break;
		}
		return motion;
	}

	// A world slide may have changed the projected displacement. Reject a
	// step which would introduce penetration after the final constraint.
	bool valid_flight_pose(int i, Vector3 at) const {
		if (nearby_air.empty()) return true;
		const FlightBody pose = flight_body(i, at);
		Vector3 normal;
		for (int j : nearby_air) {
			const real_t gap = flight_gap(pose, air_shapes[j], Vector3(), normal);
			if (gap < -.0001f && gap < flight_gap(air_shapes[i], air_shapes[j], Vector3(), normal)) return false;
		}
		return true;
	}

	void hover_turn(PhysicsDirectSpaceState3D *space, int i, Vector3 d, double delta) {
		Walker &w = walkers[i];
		const real_t yaw = w.yaw;
		face_role(i, flat(d), delta);
		if (w.yaw == yaw) return;
		const FlightBody next = flight_body(i, points[i]);
		bool blocked = false;
		air_neighbors(i, [&](int j) {
			if (blocked || !ids[j] || points[i].distance_squared_to(points[j]) > 16.f) return;
			Vector3 normal;
			blocked = flight_gap(next, air_shapes[j], Vector3(), normal) < 0;
		});
		if (!blocked && !open_sky(space, i)) blocked = !air_clear(space, i, points[i]);
		if (blocked) w.yaw = yaw;
		else air_shapes[i] = next;
	}

	// Explicit diagnostic for the long-running fixture. The simulation does
	// not pay for this traversal or for building a dictionary during play.
	Dictionary flight_density() {
		Dictionary d;
		if (!air_enabled || !mixed) return d;
		prepare_air_grid(true);
		int overlap = 0, pairs = 0, density = 0, count = 0;
		real_t depth = 0;
		int64_t first = 0, second = 0, peak = 0;
		for (int i : aircraft) {
			if (flights[i].mode == LAUNCH) continue;
			++count;
			int local = 1;
			air_neighbors(i, [&](int j) {
				const real_t distance = points[i].distance_squared_to(points[j]);
				if (distance < air_spacing*air_spacing) ++local;
				if (j >= i || distance > 16.f) return;
				++pairs;
				Vector3 normal;
				const real_t gap = flight_gap(air_shapes[i], air_shapes[j], Vector3(), normal);
				if (gap >= -.001f) return;
				++overlap;
				if (-gap > depth) {
					depth = -gap;
					first = ids[i];
					second = ids[j];
				}
			});
			if (local > density) {
				peak = ids[i];
				density = local;
			}
		}
		d["aircraft"] = count;
		d["neighbors"] = pairs;
		d["overlap"] = overlap;
		d["depth"] = depth;
		d["first"] = first;
		d["second"] = second;
		d["density"] = density;
		d["peak"] = peak;
		return d;
	}
