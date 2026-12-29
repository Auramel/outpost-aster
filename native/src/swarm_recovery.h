	struct RockSlide {
		Vector3 heading;
		int last = -2, stopped = 0, retry = 0, until = 0, attempts = 0, rejected = 0;
	};
	std::vector<RockSlide> slides;

	// Initial contacts only. HQ-14's first move_and_slide recovers overlaps
	// before it walks. A capsule cast alone skips shapes already touching it.
	bool recovery_support(PhysicsDirectSpaceState3D *space, Vector3 &point, Vector3 &normal, real_t depth, bool slide = false) {
		const Vector3 center = point + Vector3(0, STANDARD.z, 0);
		capsule->set_transform(Transform3D(Basis(), center));
		capsule->set_motion(Vector3());
		if (!space->intersect_shape(capsule, 1).is_empty()) return false;
		const Vector3 down(0, -depth, 0);
		capsule->set_motion(down);
		const auto sweep = space->cast_motion(capsule);
		capsule->set_motion(Vector3());
		if (sweep.size() < 2 || sweep[0] >= 1) return false;
		capsule->set_transform(Transform3D(Basis(), center + down * sweep[1] - Vector3(0,.003,0)));
		const Dictionary rest = space->get_rest_info(capsule);
		if (rest.is_empty()) return false;
		normal = rest["normal"];
		if (normal.y < .707107f && (!slide || normal.y <= 0)) return false;
		point += down * sweep[0];
		return true;
	}

	void recover_start(PhysicsDirectSpaceState3D *space, int i, Vector3 &at) {
		if (slides.size() < walkers.size()) slides.resize(walkers.size());
		slides[i] = RockSlide{};
		const Vector3 offset(0, STANDARD.z, 0);
		if (sector_clear(space, at + offset, Vector3())) return;
		// Sand is already seated by march_floor. Identify the initial rock
		// using the walk mask (SOLID | TANK), not a SPAWN_SCREEN-only ray.
		capsule->set_transform(Transform3D(Basis(), at + offset));
		capsule->set_motion(Vector3());
		capsule->set_exclude(clearance->get_exclude());
		const auto hits = space->intersect_shape(capsule, 1);
		capsule->set_exclude(TypedArray<RID>());
		if (hits.is_empty()) return;
		const Dictionary hit = hits[0];
		Object *collider = hit["collider"];
		if (!collider || !collider->has_meta("assault_rock")) return;

		// Project the remaining penetration against each Jolt contact plane.
		// Include the terrain again, so a steep face cannot push us under sand.
		Vector3 p = at, up;
		for (int pass = 0; pass < 12; ++pass) {
			capsule->set_transform(Transform3D(Basis(), p + offset));
			const auto pairs = space->collide_shape(capsule, 128);
			if (pairs.is_empty()) {
				if (recovery_support(space, p, up, STANDARD.y)) {
					at = p;
					walkers[i].up = up;
					return;
				}
				break;
			}
			Vector3 shift;
			for (int j = 0; j + 1 < pairs.size(); j += 2) {
				const Vector3 axis = Vector3(pairs[j+1]) - Vector3(pairs[j]);
				const real_t depth = axis.length();
				if (depth <= .00001f) continue;
				const Vector3 n = axis / depth;
				shift += n * (.4f * MAX(0.f, depth + .002f - n.dot(shift)));
			}
			if (shift.is_zero_approx()) break;
			p += shift.limit_length(STANDARD.x);
			Vector3 sand = p;
			if (!floor.march_floor(sand, up)) return;
			p.y = MAX(p.y, sand.y);
		}

		// Opposed triangles of a two-sided outcrop can pin the capsule.
		// Sweep down onto the nearest walkable surface around the overlap.
		// Keep the search local, symmetric and independent of the march goal.
		const real_t lift = 3 * STANDARD.y;
		real_t best = lift * lift;
		Vector3 result = at, support = walkers[i].up;
		for (int ring = 0; ring <= 4; ++ring) {
			const real_t reach = ring * STANDARD.x;
			if (reach * reach >= best) break;
			for (int k = 0; k < (ring ? 8 : 1); ++k) {
				const real_t angle = k * Math_TAU / 8;
				Vector3 test = at + Vector3(reach * Math::cos(angle), lift, reach * Math::sin(angle));
				if (!recovery_support(space, test, up, lift + STANDARD.y)) continue;
				Vector3 sand = test, axis;
				if (!floor.march_floor(sand, axis) || test.y < sand.y - .01f) continue;
				const real_t d = test.distance_squared_to(at);
				if (d < best) {
					best = d;
					result = test;
					support = up;
				}
			}
		}
		at = result;
		walkers[i].up = support;
	}

	// A centre ray can miss a steep rock under the rim of the foot.
	// Keep the capsule on a walkable contact, including under a low lip.
	bool rock_step(PhysicsDirectSpaceState3D *space, int i, Vector3 at, Vector3 motion, Vector3 &result) {
		const Vector3 vertical(0, 1, 0);
		Vector3 end = at + motion + vertical * .14f, up;
		if (!recovery_support(space, end, up, .36f, true)) {
			end = at + motion + vertical * .015f;
			if (!recovery_support(space, end, up, .235f, true)) return false;
		}
		// A ridge can leave only the downhill side of the capsule free.
		// Never use a steep contact to gain elevation.
		if (up.y < .707107f && (end.y >= at.y || motion.dot(up) <= 0)) return false;
		// Check the side of the capsule as well as its new support. The
		// vertical probe must not allow passage through a thin screen.
		capsule->set_transform(Transform3D(Basis(), at + vertical * (STANDARD.z + .002f)));
		capsule->set_motion(end - at);
		auto sweep = space->cast_motion(capsule);
		if (end.y < at.y && sweep.size() >= 2 && sweep[0] < 1) {
			// A straight descent can clip a crest. Also try clearing the
			// rim before the downward sweep validated by recovery_support.
			capsule->set_motion(motion);
			sweep = space->cast_motion(capsule);
		}
		capsule->set_motion(Vector3());
		if (sweep.size() < 2 || sweep[0] < 1) return false;
		walkers[i].up = up;
		result = end;
		return true;
	}

	// Only the heading is cached. route_step still checks support, actors
	// and obstacles at the normal gait speed every physics step.
	Vector3 rock_motion(int i, Vector3 motion) const {
		if (size_t(i) >= slides.size() || slides[i].until <= tick) return motion;
		return slides[i].heading * motion.length();
	}

	void slide_rock(PhysicsDirectSpaceState3D *space, int i, Vector3 at, Vector3 motion, Vector3 &result) {
		if (motion.is_zero_approx() || size_t(i) >= slides.size()) return;
		RockSlide &slide = slides[i];
		slide.until = tick;
		if (slide.last != tick - 1) {
			slide.stopped = tick;
			slide.attempts = slide.rejected = 0;
		}
		slide.last = tick;
		// Nine stopped steps at 60 Hz. Do not retry a failed probe for .4 s.
		if (tick - slide.stopped < 8 || tick < slide.retry) return;
		slide.retry = tick + 24;
		const Vector3 vertical(0, 1, 0);
		clearance->set_transform(Transform3D(Basis(), at + vertical * STANDARD.z));
		const auto contacts = space->intersect_shape(clearance, 1);
		// An empty clearance query means only the excluded sand mesh
		// touches this slope. Keep fortifications on their own route logic.
		if (!contacts.is_empty()) {
			const Dictionary hit = contacts[0];
			Object *collider = hit["collider"];
			if (!collider || !collider->has_meta("assault_rock")) return;
		}
		// A successful slide can still leave the next step obstructed.
		// Only after a whole cycle of rejected pairs probe the gaps
		// between them, starting perpendicular to the current bypass.
		static constexpr int cycle = 4;
		static constexpr real_t angles[] = {
			15 * Math_PI / 16, 3 * Math_PI / 8, 3 * Math_PI / 4,
			Math_PI / 2, Math_PI / 4, 5 * Math_PI / 8, Math_PI / 8, 7 * Math_PI / 8
		};
		const int attempt = slide.rejected < cycle ? slide.attempts++ % cycle : slide.rejected;
		Vector3 tangent, away;
		if (attempt == 0) {
			// Probe the lower rim, where a ray at chest height misses rocks.
			capsule->set_transform(Transform3D(Basis(), at + motion + vertical * (STANDARD.z - .04f)));
			capsule->set_motion(Vector3());
			const Dictionary rest = space->get_rest_info(capsule);
			Vector3 normal = rest.is_empty() ? flat(walkers[i].up) : flat(rest["normal"]);
			if (normal.length_squared() < .001f) normal = -motion;
			normal.normalize();
			tangent = vertical.cross(normal);
			away = normal * .2f;
		} else {
			// In corners the nearest contact can be the floor, hiding a
			// second face. Try another pair of headings on each retry.
			const real_t angle = angles[attempt - 1];
			tangent = vertical.cross(motion) * Math::sin(angle);
			away = motion * Math::cos(angle);
		}
		if (tangent.dot(goals[i] - at) < 0) tangent = -tangent;
		for (int side : {1, -1}) {
			const Vector3 heading = (tangent * side + away).normalized();
			// A narrow notch can admit part of one slide. Resume the
			// ordinary gait immediately after clearing the edge.
			const real_t length = motion.length() * (attempt >= 2 ? .5f : 1.f);
			if (!rock_step(space, i, at, heading * length, result)) continue;
			slide.rejected = 0;
			slide.heading = heading;
			slide.until = tick + 12;
			return;
		}
		slide.rejected = (slide.rejected + 1) % (1 + std::size(angles));
	}
