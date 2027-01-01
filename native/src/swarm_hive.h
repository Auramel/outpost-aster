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

	bool role_visible(int64_t id) const {
		const int i = resolve(id);
		return i >= 0 && sensor_visible(i);
	}

	// Charge indicators attached to the visible cores of the hive guards.
	PackedFloat32Array role_effects() {
		PackedFloat32Array rows;
		if (stars.empty()) return rows;
		auto &timer = costs_by_role;
		timer.begin();
		rows.resize(stars.size() * 12);
		float *row = rows.ptrw();
		for (int i : stars) {
			const Role &a = roles[i];
			if (!ids[i] || walkers[i].kind != K_STAR || (a.state != LOAD && a.state != JAM)) continue;
			const int core = rig_for(i).socket;
			if (core < 0 || !part_visible(i, core) || role_disabled(i)) continue;
			const Transform3D skin = part_pose(i, core);
			for (int n = 0; n < 3; ++n) {
				for (int j = 0; j < 3; ++j) *row++ = skin.basis[n][j];
				*row++ = skin.origin[n];
			}
		}
		rows.resize(row - rows.ptr());
		timer.add(timer.effects);
		return rows;
	}
