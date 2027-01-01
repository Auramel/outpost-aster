// Support is shared per shape, not per fighter. An upright insect uses the
// existing fast march corridor. Longer shells use the HQ-14 longitudinal
// solver, then the live world for steps, bridges, walls and rock contacts.
	struct BodyProbe {
		Ref<PhysicsShapeQueryParameters3D> hull, sweep;
	};
	BodyProbe probes[KIND_COUNT + 1];

	Vector4 role_capsule(int i) const {
		if (!mixed) return STANDARD;
		const RoleType &t = role_types[walkers[i].kind];
		return roles[i].cave ? t.cave : t.shape;
	}

	struct BodyAxis {
		Vector3 center, half;
		real_t radius;
	};

	BodyAxis body_axis(int i, Vector3 at) const {
		const Vector4 shape = role_capsule(i);
		const real_t extent = shape.y * .5f - shape.x;
		const Vector3 up(0,1,0);
		const Vector3 axis = shape.w == 0 ? up : Basis(up, walkers[i].yaw).get_column(2);
		return {at + up * shape.z + axis * shape.w, axis * extent, shape.x};
	}

	// Closest points on the two finite capsule axes, including parallel
	// axes, endpoint contact and any vertical difference on a slope.
	static Vector3 body_separation(const BodyAxis &a, const BodyAxis &b) {
		const Vector3 d = a.center - b.center;
		const real_t aa = a.half.length_squared(), bb = b.half.length_squared(), ab = a.half.dot(b.half);
		const real_t ad = a.half.dot(d), bd = b.half.dot(d), det = aa*bb - ab*ab;
		real_t s = det > 1e-10f ? CLAMP((ab*bd - bb*ad) / det, -1.f, 1.f) : 0;
		const real_t t = bb > 0 ? CLAMP((bd + ab*s) / bb, -1.f, 1.f) : 0;
		s = aa > 0 ? CLAMP((ab*t - ad) / aa, -1.f, 1.f) : 0;
		return d + a.half*s - b.half*t;
	}

	void index_shields() {
		shield_cells.clear();
		for (auto j = shields.rbegin(); j != shields.rend(); ++j)
			if (ids[*j] && tanks[*j]) shield_cells.cover(*j, points[*j], 7.f);
	}

	Vector3 shield_motion(int i, Vector3 at, Vector3 motion, int ignore = -1) const {
		// 7 m covers two 5.6 m shells, both offsets, and their movement
		// during this step. Multiple corrections still read current axes.
		shield_cells.test(at + motion, [&](int j) {
			if (j == i || j == ignore) return false;
			const Vector3 ahead = at + motion - points[j];
			if (ahead.length_squared() > 36.f) return false;
			const BodyAxis a = body_axis(i, at + motion), b = body_axis(j, points[j]);
			const Vector3 d = body_separation(a, b);
			const real_t radius = a.radius + b.radius;
			if (d.length_squared() >= radius*radius) return false;
			const real_t lateral = flat(d).length();
			Vector3 normal = lateral > .0001f ? flat(d) / lateral : flat(at - points[j]).normalized();
			if (normal.is_zero_approx()) normal = Vector3(i < j ? 1 : -1, 0, 0);
			const real_t clear = std::sqrt(MAX(0.f, radius*radius - d.y*d.y));
			// Limit recovery from an initial overlap. Once separated, always
			// remove the entire inward component on the proposed step.
			const real_t push = MIN(clear - lateral + .0005f, MAX(0.f, -motion.dot(normal)) + .065f);
			motion += normal * push;
			return false;
		});
		return motion;
	}

	BodyProbe &body_probe(int i) {
		const int kind = walkers[i].kind;
		const Vector4 shape = role_capsule(i);
		BodyProbe &p = probes[mixed && roles[i].cave ? KIND_COUNT : kind];
		if (p.hull.is_valid()) return p;
		const int mask = clearance->get_collision_mask() | (kind == K_RAM ? 8 : 0);
		auto query = [&](Ref<PhysicsShapeQueryParameters3D> &q, real_t pad) {
			Ref<CapsuleShape3D> volume;
			volume.instantiate();
			volume->set_height(shape.y + 2 * pad);
			volume->set_radius(shape.x + pad);
			q.instantiate();
			q->set_shape(volume);
			q->set_collision_mask(mask);
		};
		query(p.hull, 0);
		query(p.sweep, .17f);
		p.sweep->set_exclude(clearance->get_exclude());
		return p;
	}

	Transform3D body_pose(int i, Vector3 at) const {
		const Vector4 shape = role_capsule(i);
		const Basis yaw(Vector3(0,1,0), walkers[i].yaw);
		const Vector3 center = at + Vector3(0,shape.z,0) + yaw.get_column(2) * shape.w;
		return Transform3D(shape.w ? yaw * Basis(Vector3(1,0,0), real_t(Math_PI*.5)) : Basis(), center);
	}

	bool seat_body(PhysicsDirectSpaceState3D *space, int i, Vector3 &end, real_t lift, real_t depth) {
		const Vector3 up(0,1,0);
		auto &q = body_probe(i).hull;
		Transform3D pose = body_pose(i, end + up * lift);
		q->set_transform(pose);
		q->set_motion(Vector3());
		if (!space->intersect_shape(q, 1).is_empty()) return false;
		q->set_motion(-up * depth);
		const auto sweep = space->cast_motion(q);
		q->set_motion(Vector3());
		if (sweep.size() < 2 || sweep[0] >= 1) return false;
		pose.origin -= up * (depth * sweep[1] + SEAT_DEPTH);
		q->set_transform(pose);
		const Dictionary rest = space->get_rest_info(q);
		if (rest.is_empty()) return false;
		const Vector3 normal = rest["normal"];
		if (normal.y < .707107f) return false;
		end.y += lift - depth * sweep[0];
		walkers[i].up = normal;
		return true;
	}

	void seat_start(PhysicsDirectSpaceState3D *space, int i, Vector3 &at) {
		const Vector4 shape = role_capsule(i);
		if (shape == STANDARD) {
			recover_start(space, i, at);
			return;
		}
		if (seat_body(space, i, at, .5f, 1.f)) return;
		// A broad shell can overlap a shoulder of rock where a standard
		// capsule is already clear. Search a walkable seat on the same side.
		Vector3 result = at, support = walkers[i].up;
		real_t best = INFINITY;
		for (int ring = 0; ring <= 4; ++ring) {
			const real_t radius = ring * shape.x;
			if (radius*radius >= best) break;
			for (int k = 0; k < (ring ? 8 : 1); ++k) {
				const real_t angle = k * Math_TAU / 8;
				Vector3 point = at + Vector3(radius * Math::cos(angle), 0, radius * Math::sin(angle));
				if (!seat_body(space, i, point, 3.4f, 4.8f)) continue;
				const real_t d = point.distance_squared_to(at);
				if (d < best) { best = d; result = point; support = walkers[i].up; }
			}
		}
		at = result;
		walkers[i].up = support;
	}

	bool body_step(PhysicsDirectSpaceState3D *space, int i, Vector3 at, Vector3 &end, Route *r) {
		Walker &w = walkers[i];
		const Vector4 shape = role_capsule(i);
		const auto *prepared = r && ground_batch.group >= 0 ?
				ground_batch.lookup(i,ids.ptr()[i],at,end,w.up,shape,w.yaw) : nullptr;
		if (shape == STANDARD) return supported_step(space, at, end, w.up, r, prepared);
		const Vector3 motion = flat(end - at);
		const auto hit = prepared ? *prepared : floor.step(at, motion, w.up, shape, w.yaw);
		if (hit.code == SandMesh::OK) {
			const auto &sweep = body_probe(i).sweep;
			sweep->set_transform(body_pose(i, (at + hit.point) * .5f));
			if (space->intersect_shape(sweep, 1).is_empty()) {
				end = hit.point;
				w.up = hit.normal;
				return true;
			}
		}
		const real_t lift = MAX(STEP_LIFT, motion.length() + .015f);
		if (seat_body(space, i, end, lift, lift + .22f)) return true;
		// Turning a long axis on a cross-slope can raise its leading tip.
		// A second probe allows that rotation without climbing a wall.
		return shape.w && seat_body(space, i, end, .30f, .52f);
	}
