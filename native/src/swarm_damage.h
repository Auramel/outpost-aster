// Included in AsterSwarmMarch. Like AsterBug, organ 0 is the whole tail,
// organs 1..6 are independent legs. A part without an organ uses shell armor.
	struct Patch {
		int part = -1;
		Transform3D local;
	};

	struct Injury {
		int64_t generation = 0;
		double loss[7] = {};
		double burn = 0, tick_left = 0;
		int64_t source = 0;
		Vector3 ember, axis;
		Patch patches[2];
		int current = 1;
		double bleed = 0, drip = 0;
	};
	std::vector<Injury> injuries;
	PackedFloat32Array protection;
	double tail_hp = 0, leg_hp = 0, leg_loss = 0, min_fraction = 0;
	double burn_period = 0, burn_duration = 0, burn_damage = 0;

	Vector3 fatal_point, shell_center, shell_radius;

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
		shell_center = bounds.get_center();
		shell_radius = (bounds.size * .5).max(Vector3(.001, .001, .001));
		protection = armor;
		tail_hp = tail;
		leg_hp = leg;
		leg_loss = loss;
		min_fraction = fraction;
		burn_period = std::max(.01, period);
		burn_duration = duration;
		burn_damage = damage;
		injuries.assign(walkers.size(), Injury());
		for (Walker &w : walkers) w.hp = w.max_hp = health;
	}

	Injury &injury(int i) {
		Injury &state = injuries[i];
		if (state.generation != ids[i]) {
			state = Injury();
			state.generation = ids[i];
		}
		return state;
	}

	enum ShellZone { BODY, HEAD, BACK, SIDE, BELLY, LEG, JOINT, TAIL };

	int shell_zone(int i, Vector3 hit, Vector3 normal) const {
		Transform3D local = part_pose(i, 0).affine_inverse();
		Vector3 facing = local.basis.xform(normal).normalized();
		if (facing.y < -.45) return BELLY;
		if (facing.y > .50) return BACK;
		Vector3 point = local.xform(hit);
		if (point.z < -.32 && facing.z < -.36) return HEAD;
		if (std::abs(facing.x) > .46 && point.y < .37) return JOINT;
		return SIDE;
	}

	// Splash damage supplies a point inside the shell. Project the decal
	// towards the incident side, as in AsterBug._shell_contact.
	Vector3 shell_contact(Vector3 local, Vector3 normal) const {
		Vector3 offset = (local - shell_center) / shell_radius;
		if (offset.length_squared() >= 1) return local;
		int axis = normal.abs().max_axis_index();
		offset[axis] = 0;
		offset[axis] = (normal[axis] > 0 ? 1 : normal[axis] < 0 ? -1 : 0) *
				std::sqrt(std::max(real_t(0), 1 - offset.length_squared()));
		Vector3 step = shell_center + offset * shell_radius - local;
		return step.dot(normal) > 0 ? local + step.limit_length(.70) : local;
	}

	void add_patch(int i, int part, Vector3 point, Vector3 normal) {
		Injury &state = injury(i);
		state.current ^= 1;
		Patch &patch = state.patches[state.current];
		patch.part = std::max(part, 0);
		Transform3D body = part_pose(i, 0);
		Transform3D local = body.affine_inverse();
		Vector3 outward = local.basis.xform(normal).normalized();
		Vector3 at = local.xform(point);
		if (part < 0) at = shell_contact(at, outward);
		if (outward.is_zero_approx()) outward = Vector3(0, 1, 0);
		Vector3 up = std::abs(outward.y) > .92 ? Vector3(1, 0, 0) : Vector3(0, 1, 0);
		real_t size = UtilityFunctions::randf_range(.24, .38);
		Basis frame = Basis::looking_at(-outward, up).rotated(outward, UtilityFunctions::randf_range(-Math_PI, Math_PI));
		patch.local = Transform3D(frame.scaled_local(Vector3(size, size, size)), at + outward * .017);
		if (part > 0) patch.local = part_pose(i, part).affine_inverse() * body * patch.local;
		state.bleed = 1.30;
		state.drip = .065;
	}

	// 0 stale, 1 ricochet, 2 pierced, bit 4 lethal. Invalidate before any
	// effect, reward or other callback can submit another shot.
	int damage_hit(int64_t id, int part, double amount, Vector3 point, Vector3 normal, double penetration, bool area) {
		int i = resolve(id);
		if (i < 0 || size_t(i) >= injuries.size() || !(amount > 0) || protection.size() <= TAIL || surfaces.empty() ||
				part < -1 || part >= part_organs.size()) return 0;
		Walker &w = walkers[i];
		int organ = part >= 0 ? part_organs[part] : -1;
		if (organ > 6 || (organ >= 0 && (w.missing & (uint64_t(1) << organ)))) return 0;
		bool direct = !area && point.is_finite();
		int zone = organ == 0 ? TAIL : organ > 0 ? LEG : direct ? shell_zone(i, point, normal) : BODY;
		double minimum = amount * min_fraction;
		double dealt = std::max(minimum, amount - std::max(0., protection[zone] - std::max(0., penetration)));
		bool glanced = direct && dealt <= minimum;
		w.hp = std::max(0., w.hp - dealt);
		if (organ >= 0 && w.hp > 0) {
			Injury &state = injury(i);
			double hp = organ ? leg_hp : tail_hp;
			double previous = state.loss[organ];
			state.loss[organ] = std::min(hp, previous + dealt);
			if (organ && hp > 0) w.leg_factor -= leg_loss * (state.loss[organ] - previous) / hp / 6.;
			if (state.loss[organ] >= hp) {
				w.missing |= uint64_t(1) << organ;
				if (!organ) w.tail_disabled = true;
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
		if (i < 0 || size_t(i) >= injuries.size() || surfaces.empty()) return PackedVector3Array();
		Injury &state = injury(i);
		if (state.burn <= 0) state.tick_left = burn_period;
		state.source = source;
		state.burn = burn_duration;
		Transform3D local = part_pose(i, 0).affine_inverse();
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
			if (state.generation != ids[i] || state.burn <= 0) continue;
			Transform3D body = part_pose(i, 0);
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
					flames.push_back(points[i] + Vector3(0, .64, 0));
					flames.push_back(w.velocity);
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
			drops.push_back(part_pose(i, patch.part).xform(patch.local.origin));
			drops.push_back(w.velocity);
		}
		Array events;
		if (drops.is_empty() && flames.is_empty()) return events;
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
				if (patch.part < 0) continue;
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
