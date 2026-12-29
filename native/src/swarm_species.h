// Indexed by AsterBug.Kind. Profiles are read once, not looked up in scene
// dictionaries during steering. The slot is shared by all kinds and queries.
	static constexpr int KIND_COUNT = 13;
	struct Profile {
		real_t speed = 0, health = 0, aim_y = 0;
		bool heavy = false, singleton = false;
	};
	Profile profiles[KIND_COUNT];
	Dictionary species_data[KIND_COUNT];
	int species_counts[KIND_COUNT] = {};
	bool mixed = false;

	static void bind_species() {
		ClassDB::bind_method(D_METHOD("hold_entries"), &AsterSwarmMarch::hold_entries);
		ClassDB::bind_method(D_METHOD("species", "kinds", "stats"), &AsterSwarmMarch::species);
		ClassDB::bind_method(D_METHOD("kind_of", "id"), &AsterSwarmMarch::kind_of);
		ClassDB::bind_method(D_METHOD("slot_kind", "slot"), &AsterSwarmMarch::slot_kind);
		ClassDB::bind_method(D_METHOD("composition"), &AsterSwarmMarch::composition);
		ClassDB::bind_method(D_METHOD("role_handles", "kind"), &AsterSwarmMarch::role_handles);
	}

	// Register rigs before the first spawn without generating a kill or reward.
	bool hold_entries() {
		if (!mixed || tick || ids.is_empty()) return false;
		for (int k = 0; k < KIND_COUNT; ++k)
			if (species_counts[k] && !profiles[k].singleton) return false;
		ids.fill(0);
		for (int i = 0; i < ids.size(); ++i) {
			walkers[i].detailed = true;
			points[i] = Vector3(INFINITY, INFINITY, INFINITY);
		}
		indexed = false;
		return true;
	}

	void clear_species() {
		mixed = false;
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
		counts.fill(0);
		for (int i = 0; i < ids.size(); ++i)
			if (ids[i]) ++counts[walkers[i].kind];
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
		w.kind = kind;
		w.home = points[i];
		w.aim_y = p.aim_y;
		w.hp = w.max_hp = p.health;
		w.base_speed = p.speed;
		tanks[i] = p.heavy;
	}

	bool species(const PackedInt32Array &kinds, const Array &stats) {
		if (mixed || tick || ids.is_empty() || kinds.size() != ids.size() || stats.size() != KIND_COUNT) return false;
		int counts[KIND_COUNT] = {};
		for (int i = 0; i < kinds.size(); ++i) {
			const int k = kinds[i];
			if (!ids[i] || k < 0 || k >= KIND_COUNT || k == 1 || k == 4 || k == 5 || k == 11) return false;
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
		return true;
	}
