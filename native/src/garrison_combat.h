// Included by AsterSwarmMarch. The garrison owns its locks and clocks. This
// read-only query borrows the current contact grid, visibility and generation
// checks. Scratch capacity is retained, never a scene object or an array view.
	struct GuardChoice {
		int slot;
		real_t score, distance;
		bool operator<(const GuardChoice &b) const {
			if (score != b.score) return score < b.score;
			if (distance != b.distance) return distance > b.distance;
			return slot > b.slot;
		}
	};
	static constexpr int GUARD_POSTS = GARRISON_CAPACITY;
	struct GuardScan {
		Vector3 eye, front, limits, mode;
		std::vector<GuardChoice> heap;
		bool covers(const Vector3 &offset, real_t square) const {
			if (square < .01f || square > limits.x * limits.x) return false;
			const real_t planar = offset.x * offset.x + offset.z * offset.z;
			const real_t ahead = offset.dot(front);
			if (ahead < 0 || ahead * ahead < limits.y * limits.y * planar) return false;
			const real_t pitch = offset.y < 0 ? limits.z : mode.x;
			return offset.y * offset.y <= square * pitch * pitch;
		}
	};
	std::array<GuardScan, GUARD_POSTS> guard_scans;
	std::vector<uint8_t> guard_load;

	static void bind_garrison_combat() {
		ClassDB::bind_method(D_METHOD("garrison_can_aim", "posts", "index", "focus"),
			&AsterSwarmMarch::garrison_can_aim);
		ClassDB::bind_method(D_METHOD("garrison_targets", "posts", "locks", "rejected", "phase", "mask"),
			&AsterSwarmMarch::garrison_targets);
	}

	// Apply the same angular stops and range to the ballistic lead. The
	// contact itself can still be in the sector when its intercept is not.
	bool garrison_can_aim(const PackedVector3Array &posts, int index, Vector3 focus) const {
		if (index < 0 || index >= GUARD_POSTS || 4*index + 3 >= posts.size()) return false;
		const auto *row = posts.ptr() + 4*index;
		GuardScan s{row[0], row[1], row[2], row[3], {}};
		const Vector3 offset = focus - s.eye;
		return s.limits.x > 0 && s.covers(offset,offset.length_squared());
	}

	// Four rows per post: eye, horizontal sector axis, (sight, cos yaw,
	// sin depression), (sin elevation, sniper, continuation rank).
	// At most four vacancies in the standard roster share a search phase.
	// Older targets are revalidated on every step, again before firing.
	Array garrison_targets(const PackedVector3Array &posts, const PackedInt64Array &locks,
			const PackedInt64Array &rejected, int phase, int mask) {
		const int n = int(locks.size());
		if (n > GUARD_POSTS || 4*n != posts.size() || n != rejected.size() || phase < 0 || phase >= 6) return {};
		auto *space = world.is_valid() && sight.is_valid() ? world->get_direct_space_state() : nullptr;
		if (mask && !space) return {};
		PackedInt64Array selected;
		PackedVector3Array tracks;
		PackedInt32Array resume;
		selected.resize(n);
		selected.fill(0);
		tracks.resize(2*n);
		resume.resize(n);
		resume.fill(0);
		int pending[GUARD_POSTS], blocked[GUARD_POSTS], count = 0;
		const auto *packet = posts.ptr();
		const auto *held = locks.ptr();
		const auto *denied = rejected.ptr();
		Vector3 low(INFINITY,0,INFINITY), high(-INFINITY,0,-INFINITY);
		for (int k = 0; k < n; ++k) {
			auto &s = guard_scans[k];
			s.limits = packet[4*k+2];
			if (!(s.limits.x > 0) || !s.limits.is_finite()) continue;
			s.eye = packet[4*k];
			s.front = packet[4*k+1];
			s.mode = packet[4*k+3];
			if (!s.eye.is_finite() || !s.front.is_finite() || !s.mode.is_finite() || s.limits.x > 1000.f) return {};
			const bool scan = k % 6 == phase;
			blocked[k] = -1;
			const int i = resolve(held[k]);
			if (i >= 0 && gun_candidate(i, THRESHER, 0)) {
				const Vector3 center = hit_center(i), offset = center - s.eye;
				if (s.covers(offset,offset.length_squared())) {
					if (!scan || !mask || clear_line(space,s.eye,center,mask)) {
						selected[k] = held[k];
						tracks[2*k] = center;
						tracks[2*k+1] = walkers[i].velocity;
						continue;
					}
					blocked[k] = i;
				}
			}
			if (!scan) {
				resume[k] = int(s.mode.z);
				continue;
			}
			pending[count++] = k;
			s.heap.clear();
			const Vector3 extent(s.limits.x,0,s.limits.x);
			// Only the exact +Z sector excludes the entire rear half-plane.
			Vector3 lower = s.eye - extent;
			if (s.front == Vector3(0,0,1)) lower.z = s.eye.z;
			low = low.min(lower);
			high = high.max(s.eye + extent);
		}
		// Population, not population times roster size. Reuse this byte
		// array only on acquisition ticks and only for this generation.
		if (count) {
			guard_load.assign(walkers.size(), 0);
			for (int k = 0; k < n; ++k)
				if (selected[k]) ++guard_load[uint32_t(selected[k])-1];
		}
		const auto *handles = ids.ptr();
		const auto *positions = points.ptr();
		if (count) visit(low, high, 0, [&](int i) {
			if (!gun_candidate(i, THRESHER, 0)) return;
			const auto &w = walkers[i];
			const Vector3 center = hit_center(i);
			const int64_t id = handles[i];
			int neighbors = -1;
			for (int j = 0; j < count; ++j) {
				const int k = pending[j];
				auto &s = guard_scans[k];
				const Vector3 offset = center - s.eye;
				const real_t d = offset.length_squared();
				if (id == denied[k] || !s.covers(offset,d)) continue;
				// Prioritise a breach, a diving threat or a ranged weapon.
				// Rifles and emplacements otherwise share T-1 priorities.
				// Include the recovery between strikes, but never inherit
				// the previous occupant's attack after recycling a slot.
				const bool attacking = size_t(i) < routes.size() && routes[i].generation == id &&
						routes[i].stage == APPROACH && routes[i].delay > 0;
				real_t score = (w.inside || attacking) ? 10.f : 0.f;
				if (air_kind(w.kind)) score += gun_priority(i,DRAGONFLY);
				else score += gun_priority(i,THRESHER);
				if (w.kind == K_KAMIKAZE) score += 4.f;
				// Cheap tie-break for clustered attackers. Reuse this exact
				// contact cell across posts, ignoring stale or wrapped links.
				if (neighbors < 0) {
					const auto &cell = links[i];
					neighbors = 0;
					for (int j = buckets[contact_bucket(cell.x,cell.z)]; j >= 0 && neighbors < 4; j = links[j].next)
						if (j != i && links[j].x == cell.x && links[j].z == cell.z && handles[j] &&
								positions[j].distance_squared_to(positions[i]) < 16.f && gun_candidate(j, THRESHER, 0)) ++neighbors;
				}
				score += neighbors * .125f;
				if (s.mode.y > 0) {
					if (w.kind == K_CATAPULT && !w.tail_disabled) score += 6.f;
					score += MIN(5., body_protection(i) * .10);
				}
				s.heap.push_back({i,score,d});
			}
		});
		for (int j = 0; j < count; ++j) {
			const int k = pending[j];
			auto &s = guard_scans[k];
			auto &heap = s.heap;
			// Distribution is decided serially, in stable post order. The
			// second gun sees the first gun's choice in this very batch.
			for (auto &choice : heap) choice.score -= 3.f * guard_load[choice.slot];
			const int start = s.mode.z >= 0 && s.mode.z < heap.size() ? int(s.mode.z) : 0;
			auto begin = heap.begin() + start;
			if (start)
				std::nth_element(heap.begin(),begin,heap.end(),[](const GuardChoice &a, const GuardChoice &b) { return b < a; });
			std::make_heap(begin, heap.end());
			for (int rank = start; heap.size() > size_t(start); ++rank) {
				if (rank == start + 8) { resume[k] = rank; break; }
				std::pop_heap(begin, heap.end());
				const int i = heap.back().slot;
				heap.pop_back();
				// The same eye, hit centre and mask already failed in this call.
				// Consume the rank as usual so the eight-attempt budget is unchanged.
				if (i == blocked[k]) continue;
				const Vector3 center = hit_center(i);
				if (mask && !clear_line(space,s.eye,center,mask)) continue;
				selected[k] = handles[i];
				++guard_load[i];
				tracks[2*k] = center;
				tracks[2*k+1] = walkers[i].velocity;
				break;
			}
		}
		Array result;
		result.push_back(selected);
		result.push_back(tracks);
		result.push_back(resume);
		return result;
	}
