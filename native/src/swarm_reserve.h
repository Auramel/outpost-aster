// The load test replaces losses on the open approach. A falling body keeps
// its own slot, pose and wounds until the full clip has played.
	bool reinforce(const PackedVector3Array &starts, const PackedVector3Array &destinations,
			const PackedVector3Array &attributes, const PackedVector2Array &offsets, double throat) {
		const int n = starts.size();
		if (!samples || n < 1 || destinations.size() != n || attributes.size() != n || offsets.size() != n ||
				routes.size() != walkers.size() || injuries.size() != walkers.size() || world.is_null()) return false;
		int slot = 0;
		const real_t full = walkers.front().max_hp;
		for (int i = 0; i < n; ++i) {
			Vector3 p = starts[i];
			Walker fresh;
			if (!floor.march_floor(p, fresh.up) || !destinations[i].is_finite() || generation >= 0x7fffffffu) return false;
			while (slot < int(walkers.size()) && (ids[slot] || walkers[slot].fall_left > 0)) ++slot;
			if (slot == int(walkers.size())) {
				walkers.emplace_back();
				routes.emplace_back();
				injuries.emplace_back();
				ids.push_back(0);
				tanks.push_back(0);
				points.push_back(Vector3());
				goals.push_back(Vector3());
				layout.push_back(Vector3());
			}
			fresh.hp = fresh.max_hp = full;
			fresh.stride = attributes[i].x;
			fresh.half_stride = int(2 * fresh.stride);
			fresh.phase = attributes[i].y;
			fresh.rate = attributes[i].z;
			fresh.exit_z = p.z - throat;
			walkers[slot] = fresh;
			routes[slot] = Route{};
			injuries[slot] = Injury{};
			layout[11 + 3 * sections.size() + slot] = Vector3(offsets[i].x, 0, offsets[i].y);
			ids[slot] = (int64_t(++generation) << 32) | (slot + 1);
			points[slot] = p;
			goals[slot] = destinations[i];
			++slot;
		}
		if (tick % 6) epoch = grid->rebuild(points, ids, tanks, distances.x, distances.y, distances.z);
		return true;
	}
