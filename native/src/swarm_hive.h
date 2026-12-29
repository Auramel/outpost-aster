// The guards hold their own posts. Engagement is relative to that post,
// sight and the last-seen timer are shared with the assault column.
	void guard_hive(int i, Order &order, bool alive) {
		Walker &w = walkers[i];
		Role &a = roles[i];
		Route &r = routes[i];
		if (r.stage == INCOMING) {
			order.pursue = false;
			return;
		}
		if (!a.post) {
			a.post = true;
			w.home = points[i];
			a.state = WATCH;
		}
		const auto &t = role_types[w.kind];
		const bool engaged = alive && w.home.distance_squared_to(player) < t.notice * t.notice;
		order.pursue = engaged && w.home.distance_squared_to(points[i]) < 34*34;
		if (w.kind != K_STAR || role_disabled(i)) return;
		if (!engaged) {
			a.state = WATCH;
			a.left = 0;
		} else if (a.left <= 0) {
			if (a.state == LOAD) {
				a.state = JAM;
				a.left = t.duration;
			} else if (a.state == JAM) {
				a.state = WATCH;
				a.left = t.pause;
			} else {
				a.state = LOAD;
				a.left = t.charge;
				role_event(i, "charging", points[i]);
			}
		}
		constexpr double discharge = 62. / 24.;
		w.action = a.state == LOAD || a.state == JAM ? JAMMER : NORMAL;
		w.action_phase = a.state == LOAD ? discharge * (1. - a.left / t.charge) :
				a.state == JAM ? MIN(3.9, discharge + t.duration - a.left) : 0.;
	}

	bool role_jammed() const {
		for (int i : stars)
			if (ids[i] && walkers[i].kind == K_STAR && roles[i].state == JAM && !role_disabled(i)) return true;
		return false;
	}

	void reaper_pose(int i, bool started = false) {
		Walker &w = walkers[i];
		Role &a = roles[i];
		const auto &t = role_types[K_REAPER];
		if (started) a.right = !a.right;
		const bool left = (w.missing & t.left_mask) != 0, right = (w.missing & t.right_mask) != 0;
		if (left || right) a.right = left;
		w.action = SICKLE;
		if ((w.windup > 0 || w.strike_left > 0) && !(left && right) && layout.size() > 1) {
			const auto timing = layout[1];
			const double progress = w.windup > 0 ? -w.windup / timing.x : 1. - w.strike_left / timing.y;
			w.action_phase = (a.right ? 2.5 : 1.5) + .5 * progress;
		} else w.action_phase = std::fmod(a.clock, .84);
	}

	bool veil_active(int i) const {
		return ids[i] && walkers[i].kind == K_STORM && roles[i].fans < 3 &&
				points[i].z <= 170.f && points[i].z >= role_types[K_STORM].pass_z;
	}

	void veil(int i, double delta) {
		Role &a = roles[i];
		Walker &w = walkers[i];
		const auto &t = role_types[K_STORM];
		if (veil_active(i)) {
			const real_t radius = t.radius * std::pow(.74, a.fans);
			a.veil_delay -= delta;
			if (a.veil_delay <= 0) a.radius = Math::move_toward(a.radius, radius, real_t(delta * radius * .44));
			a.fan_time += delta;
			if (a.fan_time >= 66. / 24.) a.fan_time = (43. + std::fmod(a.fan_time*24. - 66., 23.)) / 24.;
		} else {
			a.radius = 0;
			if (a.fan_time > 0) {
				a.fan_time = MAX(a.fan_time, 81. / 24.) + delta;
				if (a.fan_time >= 3.95) a.fan_time = 0;
			}
		}
		w.action = a.fan_time > 0 ? FANS : NORMAL;
		w.action_phase = a.fan_time;
	}

	void index_veils() {
		veil_cells.clear();
		for (int i : storms)
			if (veil_active(i) && roles[i].radius > 0)
				veil_cells.cover(i, points[i], roles[i].radius * role_types[K_STORM].core);
	}

	// Always test the current core. Destroying fans, a death or a moved
	// target affects the next turret query even before the next grid tick.
	bool role_concealed(int i) const {
		if (veil_cells.links.empty()) return false;
		return veil_cells.test(points[i], [&](int source) {
			if (!veil_active(source)) return false;
			const real_t core = roles[source].radius * role_types[K_STORM].core;
			return points[i].distance_squared_to(points[source]) < core * core;
		});
	}

	bool role_visible(int64_t id) const {
		const int i = resolve(id);
		return i >= 0 && !walkers[i].buried && !role_concealed(i);
	}

	// Two common world-space MultiMeshes: the original 12 unlit billboards
	// per active dust cloud and the charge indicator attached to the Core.
	PackedFloat32Array role_effects(bool lamp) {
		auto &timer = costs_by_role;
		timer.begin();
		PackedFloat32Array rows;
		const auto &group = lamp ? stars : storms;
		const int limit = int(group.size()) * (lamp ? 1 : 12);
		if (!limit) return rows;
		rows.resize(limit * 12);
		float *row = rows.ptrw();
		auto write = [&](const Vector3 &point, real_t scale) {
			for (int n = 0; n < 3; ++n) {
				for (int j = 0; j < 3; ++j) *row++ = j == n ? scale : 0.f;
				*row++ = point[n];
			}
		};
		for (int i : group) {
			const Role &a = roles[i];
			if (lamp) {
				if (!ids[i] || walkers[i].kind != K_STAR || (a.state != LOAD && a.state != JAM)) continue;
				const int core = rig_for(i).socket;
				if (core < 0 || !part_visible(i, core) || role_disabled(i)) continue;
				const Transform3D skin = part_pose(i, core);
				for (int n = 0; n < 3; ++n) {
					for (int j = 0; j < 3; ++j) *row++ = skin.basis[n][j];
					*row++ = skin.origin[n];
				}
			} else if (veil_active(i)) {
				const real_t size = MAX(a.radius, 1.6f);
				for (int k = 0; k < 12; ++k) {
					const double angle = k * Math_TAU / 12. + a.clock * .82;
					const real_t radius = size * (k % 2 ? .78f : .27f);
					const Vector3 p(std::cos(angle) * radius, 1.4 + .44 * std::sin(angle * 3.), std::sin(angle) * radius);
					write(points[i] + Basis(Vector3(0,1,0), walkers[i].yaw).xform(p), size * 1.6f);
				}
			}
		}
		rows.resize(row - rows.ptr());
		timer.add(timer.effects);
		return rows;
	}
