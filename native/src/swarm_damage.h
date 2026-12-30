// Species share the anatomical layout captured from their reference rig.
// The generation, missing organ mask and accumulated damage belong to a slot.
	enum ShellZone { BODY, HEAD, BACK, SIDE, BELLY, LEG, JOINT, TAIL, WING, QUILL, GRIP, SAC };
	struct Anatomy {
		PackedFloat32Array armor;
		PackedInt32Array zones;
		PackedFloat64Array strength;
		Vector3 center, radius;
		int shell = 0;
		bool heavy = false;
		double leg_share = 0;
		void fit(AABB box) {
			center = box.get_center();
			radius = (box.size * .5).max(Vector3(.001, .001, .001));
		}
	};
	Anatomy anatomy[KIND_COUNT];
	real_t blocker_reach = 0;

	void setup_traits() {
		setup_steps();
		blocker_reach = 0;
		for (int k = 0; k < KIND_COUNT; ++k) {
			Anatomy &a = anatomy[k];
			a = Anatomy();
			const Dictionary &d = species_data[k];
			if (!d.has("dmg_armor")) continue;
			a.armor = d["dmg_armor"];
			a.zones = d["dmg_zones"];
			a.strength = d["dmg_strength"];
			a.shell = int(d["dmg_shell"]);
			a.fit(d["dmg_bounds"]);
			if (profiles[k].heavy) {
				const Vector4 body = d["dmg_capsule"];
				blocker_reach = std::max(blocker_reach, body.y * .5f + std::abs(body.w));
			}
			a.heavy = bool(d["dmg_heavy"]);
			a.leg_share = bool(d["dmg_articulated"]) ? .20 : 1. / std::max(1, int(d["dmg_legs"]));
		}
	}

	struct Patch {
		int part = -1;
		Transform3D local;
	};

	struct Injury {
		int64_t generation = 0;
		std::vector<double> loss;
		double burn = 0, tick_left = 0;
		int64_t source = 0;
		Vector3 ember, axis;
		Patch patches[2];
		int current = 1;
		double bleed = 0, drip = 0;
	};
	std::vector<Injury> injuries;
	double leg_loss = 0, min_fraction = 0;
	double burn_period = 0, burn_duration = 0, burn_damage = 0;

	Vector3 fatal_point;

	Vector3 death_point() const {
		return fatal_point;
	}

	static void bind_damage() {
		ClassDB::bind_method(D_METHOD("damage_setup", "armor", "health", "tail", "leg", "loss", "fraction", "period", "duration", "damage", "bounds"), &AsterSwarmMarch::damage_setup);
		ClassDB::bind_method(D_METHOD("damage_hit", "id", "part", "amount", "point", "normal", "penetration", "area"), &AsterSwarmMarch::damage_hit);
		ClassDB::bind_method(D_METHOD("death_point"), &AsterSwarmMarch::death_point);
		ClassDB::bind_method(D_METHOD("damage_ignite", "id", "source", "point", "normal"), &AsterSwarmMarch::damage_ignite);
		ClassDB::bind_method(D_METHOD("damage_tick", "delta"), &AsterSwarmMarch::damage_tick);
		ClassDB::bind_method(D_METHOD("embers", "handles"), &AsterSwarmMarch::embers);
		ClassDB::bind_method(D_METHOD("wounds"), &AsterSwarmMarch::wounds);
	}

	void damage_setup(const PackedFloat32Array &armor, double health, double tail, double leg, double loss,
			double fraction, double period, double duration, double damage, AABB bounds) {
		// The original single-species entry point has no species snapshot.
		Anatomy &base = anatomy[0];
		if (!species_data[0].has("dmg_armor")) {
			base.armor = armor;
			base.fit(bounds);
			base.leg_share = 1. / 6.;
			base.zones.resize(7);
			base.strength.resize(7);
			for (int j = 0; j < 7; ++j) {
				base.zones[j] = j ? LEG : TAIL;
				base.strength[j] = j ? leg : tail;
			}
		}
		leg_loss = loss;
		min_fraction = fraction;
		burn_period = std::max(.01, period);
		burn_duration = duration;
		burn_damage = damage;
		injuries.assign(walkers.size(), Injury());
		for (Walker &w : walkers) {
			if (!species_data[w.kind].has("hp")) w.hp = w.max_hp = health;
		}
	}

	Injury &injury(int i) {
		Injury &state = injuries[i];
		if (state.generation != ids[i]) {
			state = Injury();
			state.generation = ids[i];
			state.loss.resize(anatomy[walkers[i].kind].zones.size());
		}
		return state;
	}

	int shell_zone(int i, Vector3 hit, Vector3 normal) const {
		Transform3D local = (rig_for(i).articulated ? root_pose(i) : part_pose(i, 0)).affine_inverse();
		Vector3 facing = local.basis.xform(normal).normalized();
		if (facing.y < -.45) return BELLY;
		if (facing.y > .50) return BACK;
		Vector3 point = local.xform(hit);
		bool tank = profiles[walkers[i].kind].heavy;
		if (point.z < (tank ? -.62 : -.32) && facing.z < -.36) return HEAD;
		if (std::abs(facing.x) > .46 && point.y < (tank ? .53 : .37)) return JOINT;
		return SIDE;
	}

	// Splash damage supplies a point inside the shell. Project the decal
	// towards the incident side, as in AsterBug._shell_contact.
	Vector3 shell_contact(const Anatomy &a, Vector3 local, Vector3 normal) const {
		Vector3 offset = (local - a.center) / a.radius;
		if (offset.length_squared() >= 1) return local;
		int axis = normal.abs().max_axis_index();
		offset[axis] = 0;
		offset[axis] = (normal[axis] > 0 ? 1 : normal[axis] < 0 ? -1 : 0) *
				std::sqrt(std::max(real_t(0), 1 - offset.length_squared()));
		Vector3 step = a.center + offset * a.radius - local;
		return step.dot(normal) > 0 ? local + step.limit_length(.70) : local;
	}

	void add_patch(int i, int part, Vector3 point, Vector3 normal) {
		Injury &state = injury(i);
		state.current ^= 1;
		Patch &patch = state.patches[state.current];
		const Anatomy &a = anatomy[walkers[i].kind];
		patch.part = part < 0 ? a.shell : part;
		Transform3D body = part_pose(i, a.shell);
		Transform3D local = body.affine_inverse();
		Vector3 outward = local.basis.xform(normal).normalized();
		Vector3 at = local.xform(point);
		if (part < 0) at = shell_contact(a, at, outward);
		if (outward.is_zero_approx()) outward = Vector3(0, 1, 0);
		Vector3 up = std::abs(outward.y) > .92 ? Vector3(1, 0, 0) : Vector3(0, 1, 0);
		real_t size = UtilityFunctions::randf_range(.24, .38);
		Basis frame = Basis::looking_at(-outward, up).rotated(outward, UtilityFunctions::randf_range(-Math_PI, Math_PI));
		patch.local = Transform3D(frame.scaled_local(Vector3(size, size, size)), at + outward * .017);
		if (part >= 0 && part != a.shell) patch.local = part_pose(i, part).affine_inverse() * body * patch.local;
		state.bleed = 1.30;
		state.drip = .065;
	}

	// 0 stale, 1 ricochet, 2 pierced, bit 4 lethal. Invalidate before any
	// effect, reward or other callback can submit another shot.
	int damage_hit(int64_t id, int part, double amount, Vector3 point, Vector3 normal, double penetration, bool area) {
		int i = resolve(id);
		if (i < 0 || size_t(i) >= injuries.size() || !(amount > 0)) return 0;
		Walker &w = walkers[i];
		const auto &rig = rig_for(i);
		const Anatomy &a = anatomy[w.kind];
		if (rig.surfaces.empty() || part < -1 || part >= rig.part_organs.size()) return 0;
		int organ = part >= 0 ? rig.part_organs[part] : -1;
		bool direct = !area && point.is_finite();
		// Digging removes direct collision, but ongoing burns and artillery
		// still tick, as in AsterBug. Mine blasts exclude buried slots upstream.
		if (w.buried && (direct || part >= 0)) return 0;
		if (organ >= 64 || organ >= a.zones.size() || organ >= a.strength.size() ||
				(part >= 0 && !part_visible(i, part))) return 0;
		int zone = organ >= 0 ? a.zones[organ] : direct ? shell_zone(i, point, normal) : BODY;
		if (zone < 0 || zone >= a.armor.size()) return 0;
		double minimum = amount * min_fraction;
		double dealt = std::max(minimum, amount - std::max(0., a.armor[zone] - std::max(0., penetration)));
		bool glanced = direct && dealt <= minimum;
		w.hp = std::max(0., w.hp - dealt);
		if (organ >= 0 && (w.hp > 0 || zone == WING)) {
			Injury &state = injury(i);
			double hp = a.strength[organ];
			double previous = state.loss[organ];
			state.loss[organ] = std::min(hp, previous + dealt);
			if (zone == LEG && hp > 0) {
				double cost = leg_loss * (state.loss[organ] - previous) / hp * a.leg_share;
				w.leg_factor = std::max(1. - leg_loss, w.leg_factor - cost);
			}
			if (zone == WING && air_kind(w.kind) && hp > 0) {
				// HQ-14 scales cruise, climb and descent by both surviving wings.
				double integrity = 0;
				for (int j = 0; j < a.zones.size(); ++j)
					if (a.zones[j] == WING && a.strength[j] > 0) integrity += 1. - state.loss[j] / a.strength[j];
				flights[i].wing_factor = 1. - profiles[w.kind].wing_loss * (1. - integrity * .5);
			}
			if (state.loss[organ] >= hp) {
				w.missing |= uint64_t(1) << organ;
				if (zone == TAIL) w.tail_disabled = true;
				if (air_kind(w.kind)) {
					if (zone == WING || (zone == SAC && w.kind == K_KAMIKAZE)) w.hp = 0;
					if (zone == GRIP) {
						flights[i].grip_lost = true;
						unlink_flight(i, false);
					}
				} else if (species_counts[w.kind]) role_lost(i);
			}
		}
		if (!glanced && point.is_finite()) {
			if (organ < 0) add_patch(i, part, point, normal);
			w.flinch = .16;
			w.recoil = Basis(Vector3(0, 1, 0), -w.yaw).xform(-normal);
		}
		int result = glanced ? 1 : 2;
		if (w.hp > 0) return result;
		fatal_point = points[i];
		kill(i);
		return result | 4;
	}

	PackedVector3Array damage_ignite(int64_t id, int64_t source, Vector3 point, Vector3 normal) {
		int i = resolve(id);
		if (i < 0 || size_t(i) >= injuries.size() || walkers[i].buried || rig_for(i).surfaces.empty()) return PackedVector3Array();
		Injury &state = injury(i);
		if (state.burn <= 0) state.tick_left = burn_period;
		state.source = source;
		state.burn = burn_duration;
		Transform3D local = part_pose(i, anatomy[walkers[i].kind].shell).affine_inverse();
		state.ember = local.xform(point);
		state.axis = local.basis.xform(normal);
		return aim(i);
	}

	// A single request for the active cosmetic fire budget. A zero axis
	// marks a dead or expired entry, including a reused slot.
	PackedVector3Array embers(const PackedInt64Array &handles) const {
		PackedVector3Array data;
		data.resize(handles.size() * 3);
		data.fill(Vector3());
		for (int n = 0; n < handles.size(); ++n) {
			int i = resolve(handles[n]);
			if (i < 0 || size_t(i) >= injuries.size()) continue;
			const Injury &state = injuries[i];
			if (state.generation != ids[i] || state.burn <= 0 || walkers[i].buried) continue;
			Transform3D body = part_pose(i, anatomy[walkers[i].kind].shell);
			data[3*n] = body.xform(state.ember);
			data[3*n+1] = body.basis.xform(state.axis).normalized();
			data[3*n+2] = walkers[i].velocity;
		}
		return data;
	}

	Array damage_tick(double delta) {
		PackedVector3Array drops, flames, positions;
		PackedInt64Array deaths;
		for (int i = 0; i < int(injuries.size()) && i < int(walkers.size()); ++i) {
			Walker &w = walkers[i];
			if (w.detailed && w.fall_left <= 0) continue;
			if (w.flinch > 0) w.flinch = std::max(0., w.flinch - delta);
			Injury &state = injuries[i];
			if (!state.generation || (!w.detailed && state.generation != ids[i])) continue;
			if (!w.detailed && state.burn > 0) {
				state.tick_left -= std::min(delta, state.burn);
				state.burn = std::max(0., state.burn - delta);
				if (state.tick_left <= .00001) {
					double ticks = 1 + std::floor(std::max(0., -state.tick_left) / burn_period);
					state.tick_left += burn_period * ticks;
					if (!w.buried) {
						flames.push_back(points[i] + Vector3(0, w.aim_y, 0));
						flames.push_back(w.velocity);
					}
					if (damage_hit(state.generation, -1, burn_damage * ticks, Vector3(INFINITY, INFINITY, INFINITY),
							Vector3(0, 1, 0), INFINITY, false) & 4) {
						deaths.push_back(state.generation);
						deaths.push_back(state.source);
						positions.push_back(fatal_point);
						continue;
					}
				}
			}
			if (state.bleed <= 0) continue;
			state.bleed -= delta;
			state.drip -= delta;
			if (state.drip > 0) continue;
			state.drip = .14;
			const Patch &patch = state.patches[state.current];
			if (patch.part < 0 || !part_visible(i, patch.part)) continue;
			drops.push_back(part_pose(i, patch.part).xform(patch.local.origin));
			drops.push_back(w.velocity);
		}
		Array events;
		if (drops.is_empty() && flames.is_empty() && deaths.is_empty()) return events;
		events.push_back(drops);
		events.push_back(flames);
		events.push_back(deaths);
		events.push_back(positions);
		return events;
	}

	PackedFloat32Array wounds() const {
		PackedFloat32Array data;
		int count = 0;
		for (int i = 0; i < int(injuries.size()) && i < int(walkers.size()); ++i) {
			const Walker &w = walkers[i];
			const Injury &state = injuries[i];
			if (!state.generation || (w.detailed ? w.fall_left <= 0 : state.generation != ids[i])) continue;
			for (const Patch &patch : state.patches) {
				if (patch.part < 0 || !part_visible(i, patch.part)) continue;
				if (!count) data.resize(24 * injuries.size());
				Transform3D world_pose = part_pose(i, patch.part) * patch.local;
				float *row = data.ptrw() + count;
				for (int r = 0; r < 3; ++r) {
					for (int c = 0; c < 3; ++c) *row++ = world_pose.basis[r][c];
					*row++ = world_pose.origin[r];
				}
				count += 12;
			}
		}
		data.resize(count);
		return data;
	}
