// Admissions share a batch with the load-test reserve. A falling body keeps
// its own slot, pose and wounds until the full clip has played.
	// A seated passenger has no ground support in the hive. Both slots
	// are admitted together, before the flight is exposed to the scene.
	bool reserve_pair(const Vector3 &origin, real_t phase) {
		PackedVector3Array starts, traits;
		PackedInt32Array kinds;
		PackedVector2Array lanes;
		for (int k : {int(K_TRANSPORTER), int(K_RIPPER)}) {
			kinds.push_back(k);
			starts.push_back(origin);
			traits.push_back(Vector3(0, phase, 1));
			lanes.push_back(Vector2());
		}
		return admit_slots(starts, starts, traits, lanes, 0., kinds, true);
	}

	bool reinforce(const PackedVector3Array &starts, const PackedVector3Array &destinations,
			const PackedVector3Array &attributes, const PackedVector2Array &offsets, double throat, const PackedInt32Array &kinds) {
		return admit_slots(starts, destinations, attributes, offsets, throat, kinds, false);
	}

	bool admit_slots(const PackedVector3Array &starts, const PackedVector3Array &destinations,
			const PackedVector3Array &attributes, const PackedVector2Array &offsets, double throat, const PackedInt32Array &kinds, bool pair) {
		admitted_ids.clear();
		const int n = starts.size();
		if (!samples || n < 1 || destinations.size() != n || attributes.size() != n || offsets.size() != n ||
				routes.size() != walkers.size() || injuries.size() != walkers.size() || world.is_null()) return false;
		if (mixed ? kinds.size() != n : !kinds.is_empty()) return false;
		if (generation >= 0x80000000u - uint32_t(n)) return false;
		PackedVector3Array seats = starts;
		PackedVector3Array normals;
		normals.resize(n);
		auto counts = living;
		// Reject the whole batch before consuming a generation or a free slot.
		for (int i = 0; i < n; ++i) {
			if (!seats[i].is_finite() || (!pair && !(mixed && air_kind(kinds[i])) && !floor.march_floor(seats[i], normals[i])) ||
					!destinations[i].is_finite() || !attributes[i].is_finite() || !offsets[i].is_finite()) return false;
			if (mixed) {
				const int k = kinds[i];
				if (k < 0 || k >= KIND_COUNT || (air_storm && air_kind(k)) || ++counts[k] > species_counts[k]) return false;
			}
		}
		admitted_ids.resize(n);
		int slot = first_free;
		const real_t full = walkers.front().max_hp;
		for (int i = 0; i < n; ++i) {
			Vector3 p = seats[i];
			Walker fresh;
			fresh.up = normals[i];
			fresh.base_speed = speed;
			fresh.home = p;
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
			admitted_ids[i] = ids[slot];
			points[slot] = p;
			goals[slot] = destinations[i];
			if (mixed) {
				identify(slot, kinds[i]);
				spawn_role(slot);
				spawn_flight(slot);
				// Damage can arrive before the first movement step. A newly
				// killed flyer must never inherit the previous occupant's pose.
				if (air_kind(kinds[i])) wing_step(slot, 0.);
			}
			++slot;
		}
		first_free = slot;
		indexed = false;
		// An entire release tick shares one rebuild. A mid-tick round
		// still refreshes the independent contact index on demand.
		spacing_dirty = true;
		return true;
	}
