// The snapshot is in the same order as game.nearest_building, followed
// by support robots. Target handles may disappear between any two steps.
	enum TargetClass { ROLE_PLAYER, ROLE_CORE, ROLE_WALL, ROLE_GUN, ROLE_SITE, ROLE_ROBOT, ROLE_CREW, ROLE_POST };
	struct TargetBox {
		Vector3 lo, hi;
		Basis basis;
		bool authored = false, gate = false;
	};
	struct RoleTarget {
		int64_t id = 0;
		int type = -1, index = -1, gun = -1, ramp = -1;
		bool courier = false, live = false, blocking = false, open = false;
		real_t detection = 0;
		Vector3 at, aim, velocity;
		TargetBox box;
		bool defender() const { return type == ROLE_CREW || type == ROLE_POST; }
		bool battery() const { return gun == 3; } // AsterTurretTuning.Type.BULBA
		Vector3 local(Vector3 p) const { return box.basis.xform_inv(p - at); }
		Vector3 global(Vector3 p) const { return at + box.basis.xform(p); }
		Vector3 closest(Vector3 p) const {
			return type == ROLE_PLAYER || type == ROLE_ROBOT || defender() ? aim : global(local(p).clamp(box.lo, box.hi));
		}
	};
	std::vector<RoleTarget> role_scene;
	std::vector<TargetBox> role_boxes;

	using ProfileClock = std::chrono::steady_clock;
	struct Cost {
		bool enabled = false;
		int64_t flight = 0, wings = 0;
		int64_t steps = 0, world = 0, decisions = 0, abilities = 0, movement = 0, effects = 0;
		ProfileClock::time_point mark;
		void begin() { if (enabled) mark = ProfileClock::now(); }
		void add(int64_t &field) {
			if (!enabled) return;
			const auto end = ProfileClock::now();
			field += std::chrono::duration_cast<std::chrono::nanoseconds>(end - mark).count();
			mark = end;
		}
	} costs_by_role;

	void role_profile(bool enable) {
		if (enable) costs_by_role = Cost{};
		costs_by_role.enabled = enable;
	}

	Dictionary role_costs() const {
		Dictionary result;
		result["steps"] = costs_by_role.steps;
		result["flight"] = costs_by_role.flight * .001;
		result["wings"] = costs_by_role.wings * .001;
		result["world"] = costs_by_role.world * .001;
		result["decisions"] = costs_by_role.decisions * .001;
		result["abilities"] = costs_by_role.abilities * .001;
		result["movement"] = costs_by_role.movement * .001;
		result["effects"] = costs_by_role.effects * .001;
		return result;
	}

	void role_bounds(const PackedVector3Array &data) {
		role_boxes.clear();
		if (data.size() % 3) return;
		for (int j = 0; j < data.size(); j += 3) {
			const auto flags = data[j+2];
			role_boxes.push_back({data[j], data[j+1], Basis(Vector3(0,1,0), flags.x), flags.y != 0, flags.z != 0});
		}
	}

	void role_world(const PackedInt64Array &handles, const PackedVector3Array &data) {
		auto &timer = costs_by_role;
		timer.begin();
		role_scene.clear();
		if (!mixed || data.size() != 5 * handles.size() || size_t(handles.size()) < 1 + role_boxes.size()) return;
		role_scene.reserve(handles.size());
		for (int i = 0; i < handles.size(); ++i) {
			const Vector3 flags = data[5*i+3], extra = data[5*i+4];
			RoleTarget t;
			t.id = handles[i];
			t.type = int(flags.x);
			t.live = flags.y > 0;
			t.courier = t.type == ROLE_ROBOT && flags.z != 0;
			t.at = data[5*i];
			t.aim = data[5*i+1];
			t.velocity = data[5*i+2];
			if (t.type == ROLE_WALL || t.type == ROLE_CORE) {
				if (i <= 0 || size_t(i-1) >= role_boxes.size()) { role_scene.clear(); return; }
				t.index = i - 2;
				t.box = role_boxes[i-1];
				t.blocking = flags.z != 0;
				t.open = extra.x != 0;
			} else if (t.type == ROLE_GUN || t.type == ROLE_SITE) {
				const bool gun = t.type == ROLE_GUN;
				t.gun = gun ? int(flags.z) : -1;
				t.detection = extra.x;
				t.ramp = gun ? int(extra.z) : -1;
				t.box.basis = Basis(Vector3(0,1,0), extra.y);
				t.box.hi = gun ? Vector3(.87f,1.50f,.80f) : Vector3(.85f,1.30f,.74f);
				t.box.lo = Vector3(-t.box.hi.x, 0, -t.box.hi.z);
			}
			role_scene.push_back(t);
		}
		timer.add(timer.world);
	}

	const RoleTarget *role_target(int64_t id) const {
		if (id) for (const auto &t : role_scene)
			if (t.id == id) return t.live ? &t : nullptr;
		return nullptr;
	}

	const RoleTarget *nearest_building(Vector3 at, bool from_ground) const {
		const RoleTarget *selected = nullptr;
		real_t nearest = INFINITY;
		for (const RoleTarget &t : role_scene) {
			if (!t.live || t.type == ROLE_PLAYER || t.type == ROLE_ROBOT || t.defender()) continue;
			real_t d = at.distance_squared_to(t.closest(at));
			if (from_ground && t.type == ROLE_GUN) {
				const real_t rise = MAX(0.f, t.at.y - at.y);
				d += 2 * rise * rise;
			}
			if (d < nearest) {
				selected = &t;
				nearest = d;
			}
		}
		return selected;
	}

	// 0 is an unobstructed ray, -1 is terrain. A hit on a gate leaf
	// reports the owning structure through AsterArt's target metadata.
	int64_t first_obstacle(PhysicsDirectSpaceState3D *space, Vector3 from, Vector3 to, int mask, Vector3 *point = nullptr) {
		sight->set_from(from);
		sight->set_to(to);
		sight->set_collision_mask(mask);
		const Dictionary hit = space->intersect_ray(sight);
		if (hit.is_empty()) return 0;
		if (point) *point = hit["position"];
		Object *collider = hit["collider"];
		if (!collider || !collider->has_meta("target")) return -1;
		const Variant owner = collider->get_meta("target");
		Object *target = owner.get_type() == Variant::OBJECT ? owner.get_validated_object() : nullptr;
		return target ? int64_t(target->get_instance_id()) : -1;
	}

	bool reachable(PhysicsDirectSpaceState3D *space, Vector3 from, Vector3 to, const RoleTarget &t, int mask = 9) {
		const int64_t obstruction = first_obstacle(space, from, to, mask);
		return !obstruction || obstruction == t.id;
	}

	void face_role(int i, Vector3 direction, double delta) {
		if (direction.length_squared() <= .0001f) return;
		Walker &w = walkers[i];
		const double turn = !tanks[i] ? 10. : (roles[i].cave ? 4. : 2.);
		w.yaw = real_t(UtilityFunctions::rotate_toward(w.yaw, Math::atan2(-double(direction.x), -double(direction.z)), delta * turn));
	}

	bool role_confined(int i) const {
		return mixed && size_t(i) < roles.size() && roles[i].entry < roles[i].confined &&
				(size_t(i) >= routes.size() || routes[i].stage == INCOMING);
	}

	Vector3 role_head(int i) const { return hit_center(i); }
