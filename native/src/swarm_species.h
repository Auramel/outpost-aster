// Indexed by AsterBug.Kind. Profiles are read once, not looked up in scene
// dictionaries during steering. The slot is shared by all kinds and queries.
	static constexpr int KIND_COUNT = 12;
	struct Profile {
		real_t speed = 0, health = 0, aim_y = 0;
		real_t audible = 0, wing_loss = 0;
		double duration = 0;
		bool heavy = false, singleton = false;
	};
	Profile profiles[KIND_COUNT];
	Dictionary species_data[KIND_COUNT];
	int species_counts[KIND_COUNT] = {};
	std::array<int, KIND_COUNT> living{};
	int first_free = 0;
	bool mixed = false;

	static void bind_species() {
		ClassDB::bind_method(D_METHOD("spacing_counters"), &AsterSwarmMarch::spacing_counters);
		ClassDB::bind_method(D_METHOD("open_roster"), &AsterSwarmMarch::open_roster);
		ClassDB::bind_method(D_METHOD("reserve_pair", "origin", "phase"), &AsterSwarmMarch::reserve_pair);
		ClassDB::bind_method(D_METHOD("admissions"), &AsterSwarmMarch::admissions);
		ClassDB::bind_method(D_METHOD("clear_exit", "point"), &AsterSwarmMarch::clear_exit);
		ClassDB::bind_method(D_METHOD("hold_entries"), &AsterSwarmMarch::hold_entries);
		ClassDB::bind_method(D_METHOD("species", "kinds", "stats"), &AsterSwarmMarch::species);
		ClassDB::bind_method(D_METHOD("kind_of", "id"), &AsterSwarmMarch::kind_of);
		ClassDB::bind_method(D_METHOD("slot_kind", "slot"), &AsterSwarmMarch::slot_kind);
		ClassDB::bind_method(D_METHOD("composition"), &AsterSwarmMarch::composition);
		ClassDB::bind_method(D_METHOD("role_handles", "kind"), &AsterSwarmMarch::role_handles);
	}

	// The match director owns quotas. A template slot is never a live spawn.
	Dictionary spacing_counters() const { return grid.is_valid() ? grid->counters() : Dictionary(); }
	PackedInt64Array admitted_ids;
	PackedInt64Array admissions() const { return admitted_ids; }

	bool clear_exit(const Vector3 &point) const {
		for (int i = 0; i < ids.size(); ++i)
			if (ids[i] && points[i].distance_squared_to(point) < 4.4f) return false;
		return true;
	}

	bool open_roster() {
		if (!mixed || tick || ids.size() != KIND_COUNT) return false;
		for (int k = 0; k < KIND_COUNT; ++k)
			if (species_counts[k] != 1 || !ids[k]) return false;
		for (int k = 0; k < KIND_COUNT; ++k)
			if (!profiles[k].singleton) species_counts[k] = 0x7fffffff;
		return empty_entries();
	}

	// Register rigs before the first spawn without generating a kill or reward.
	bool hold_entries() {
		if (!mixed || tick || ids.is_empty()) return false;
		for (int k = 0; k < KIND_COUNT; ++k)
			if (species_counts[k] && !profiles[k].singleton) return false;
		return empty_entries();
	}

	bool empty_entries() {
		ids.fill(0);
		living.fill(0);
		first_free = 0;
		for (int i = 0; i < ids.size(); ++i) {
			walkers[i].detailed = true;
			points[i] = Vector3(INFINITY, INFINITY, INFINITY);
		}
		indexed = false;
		return true;
	}

	void clear_species() {
		admitted_ids.clear();
		living.fill(0);
		first_free = 0;
		mixed = false;
		air_enabled = air_storm = false;
		air_revision = 0;
		air_boundary.clear();
		flights.clear();
		reset_flight();
		// In godot-cpp 4.5 Dictionary move assignment overwrites opaque
		// storage. Copy assignment first releases the old variant payload.
		const Dictionary empty;
		for (int k = 0; k < KIND_COUNT; ++k) {
			profiles[k] = Profile();
			species_data[k] = empty;
			species_counts[k] = 0;
		}
		reset_roles();
		setup_traits();
	}

	int slot_kind(int slot) const {
		return slot < 0 || slot >= int(walkers.size()) ? -1 : walkers[slot].kind;
	}

	int kind_of(int64_t id) const { return slot_kind(resolve(id)); }

	PackedInt32Array composition() const {
		PackedInt32Array counts;
		counts.resize(KIND_COUNT);
		if (mixed) std::copy(living.begin(),living.end(),counts.ptrw());
		else {
			counts.fill(0);
			for (int i = 0; i < ids.size(); ++i)
				if (ids[i]) ++counts[walkers[i].kind];
		}
		return counts;
	}

	PackedInt64Array role_handles(int kind) const {
		PackedInt64Array handles;
		for (int i = 0; i < ids.size(); ++i)
			if (ids[i] && walkers[i].kind == kind) handles.push_back(ids[i]);
		return handles;
	}

	void identify(int i, int kind) {
		Walker &w = walkers[i];
		const Profile &p = profiles[kind];
		++living[kind];
		w.kind = kind;
		if (air_kind(kind)) {
			air_enabled = true;
			points[i] = w.home;
			w.airborne = true;
			w.up = Vector3(0,1,0);
		}
		w.home = points[i];
		w.aim_y = p.aim_y;
		w.hp = w.max_hp = p.health;
		w.base_speed = p.speed;
		tanks[i] = p.heavy;
	}

	// Keep the lowest recyclable slot, preserving the original scan order.
	// An expired handle no longer counts against its kind's quota, but
	// the slot remains reserved until its falling animation completes.
	void retire(int i) {
		if (mixed) --living[walkers[i].kind];
		ids[i] = 0;
		points[i] = Vector3(INFINITY, INFINITY, INFINITY);
		if (walkers[i].fall_left <= 0) first_free = MIN(first_free,i);
	}

	void species_fall_finished(int i) {
		--falling;
		first_free = MIN(first_free,i);
	}

	bool species(const PackedInt32Array &kinds, const Array &stats) {
		if (mixed || tick || ids.is_empty() || kinds.size() != ids.size() || stats.size() != KIND_COUNT) return false;
		int counts[KIND_COUNT] = {};
		for (int i = 0; i < kinds.size(); ++i) {
			const int k = kinds[i];
			if (!ids[i] || k < 0 || k >= KIND_COUNT) return false;
			++counts[k];
		}
		Profile parsed[KIND_COUNT];
		for (int k = 0; k < KIND_COUNT; ++k) {
			if (!counts[k]) continue;
			if (stats[k].get_type() != Variant::DICTIONARY) return false;
			const Dictionary d = stats[k];
			Profile &p = parsed[k];
			p.speed = d.get("speed", 0.);
			p.health = d.get("hp", 0.);
			p.aim_y = d.get("aim_y", 0.);
			if (air_kind(k)) {
				p.audible = d.get("air_audible", 0.);
				p.wing_loss = d.get("wing_loss", 0.);
				p.duration = d.get("air_fall", 0.);
				if (p.duration <= 0 || p.audible <= 0) return false;
			}
			p.heavy = k == 2 || k == 8;
			p.singleton = k == 8 || k == 9 || k == 10;
			if (!(p.speed > 0 && p.health > 0 && p.aim_y > 0) || !std::isfinite(p.health + p.speed + p.aim_y)
					|| (p.singleton && counts[k] > 1)) return false;
		}
		for (int k = 0; k < KIND_COUNT; ++k) {
			if (!counts[k]) continue;
			const Dictionary snapshot = Dictionary(stats[k]).duplicate();
			species_data[k] = snapshot;
			species_counts[k] = counts[k];
			profiles[k] = parsed[k];
		}
		mixed = true;
		for (int i = 0; i < kinds.size(); ++i) identify(i, kinds[i]);
		setup_traits();
		setup_roles();
		setup_flight();
		return true;
	}
