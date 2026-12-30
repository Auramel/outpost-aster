	static void bind_contacts() {
		ClassDB::bind_method(D_METHOD("contacts", "detected", "diagnostics"), &AsterSwarmMarch::live_contacts, DEFVAL(false), DEFVAL(false));
		ClassDB::bind_method(D_METHOD("mine_contact", "point", "radius"), &AsterSwarmMarch::mine_contact);
		ClassDB::bind_method(D_METHOD("block_player", "from", "to", "radius", "height", "center_y"), &AsterSwarmMarch::block_player);
		ClassDB::bind_method(D_METHOD("stance_clear", "pose", "radius", "height", "motion"), &AsterSwarmMarch::stance_clear);
		ClassDB::bind_method(D_METHOD("rank_gun", "pivot", "reach", "radius", "front", "minimum", "penalty", "impacts", "gun"), &AsterSwarmMarch::rank_gun);
		ClassDB::bind_method(D_METHOD("gun_track", "id", "gun", "front"), &AsterSwarmMarch::gun_track);
		ClassDB::bind_method(D_METHOD("bounds", "id"), &AsterSwarmMarch::bounds);
		ClassDB::bind_method(D_METHOD("recon", "id"), &AsterSwarmMarch::recon);
		ClassDB::bind_method(D_METHOD("dust", "cursor", "limit"), &AsterSwarmMarch::dust);
	}

	bool mine_contact(Vector3 point, real_t radius) const {
		if (!(radius > 0) || !point.is_finite() || !std::isfinite(radius)) return false;
		bool triggered = false;
		visit(point, point, radius, [&](int i) {
			if (walkers[i].buried || off_ground(i)) return;
			Vector3 gap = points[i] - point;
			gap.y = 0;
			if (gap.length_squared() <= radius * radius) triggered = true;
		});
		return triggered;
	}

	// The same capsule sweep also checks standing up and the separate leg
	// volume when prone. In these two cases a blocked stance is rejected.
	// Advance to the separating plane, remove only inward motion, then
	// let CharacterBody3D sweep that motion against buildings and terrain.
	Vector3 block_player(Vector3 from, Vector3 to, real_t radius, real_t height, real_t center_y) const {
		const Vector3 offset(0,center_y,0), half(0,std::max(0.f, height * .5f - radius),0);
		operator_sweep(from, to, offset, half, radius, false);
		return to;
	}

	bool stance_clear(Transform3D pose, real_t radius, real_t height, Vector3 motion) const {
		Vector3 end = pose.origin + motion;
		const Vector3 half = pose.basis.get_column(1) * std::max(0.f, height * .5f - radius);
		return !operator_sweep(pose.origin, end, Vector3(), half, radius, true);
	}

	bool operator_sweep(Vector3 from, Vector3 &to, Vector3 offset, Vector3 half, real_t radius, bool test) const {
		if (!blocker_reach || !from.is_finite() || !to.is_finite() || !(radius > 0)) return false;
		const auto nearby = candidates(from, to, blocker_reach + radius + flat(half).length() + .01f, true);
		for (int pass = 0; pass < 3; ++pass) {
			bool changed = false;
			for (int i : nearby) {
				const Walker &w = walkers[i];
				if (!profiles[w.kind].heavy) continue;
				const BodyAxis body = body_axis(i, points[i]);
				const real_t limit = radius + body.radius + .001f;
				const Vector3 lateral(std::cos(w.yaw), 0, -std::sin(w.yaw));
				Vector3 cursor = from;
				for (int step = 0; step < 12; ++step) {
					const BodyAxis actor{cursor + offset, half, radius};
					const Vector3 gap = body_separation(actor, body);
					const real_t d = gap.length();
					Vector3 direction = d > .00001f ? gap / d : lateral;
					Vector3 motion = to - cursor;
					const real_t closing = -direction.dot(motion);
					if (closing <= d - limit + .00001f) break;
					if (d <= limit + .0001f) {
						if (test) return true;
						// A low stance contacts the lower hemisphere. Project
						// sideways there so the tank cannot drive the operator
						// through the ground and walk over a prone character.
						if (direction.y < 0 && gap.y > -limit) {
							Vector3 side = flat(direction);
							if (side.length_squared() > .0001f)
								to += side * ((closing + limit - d) / side.length_squared());
							else
								to += lateral * std::sqrt(limit * limit - gap.y * gap.y);
						} else to += direction * (closing + limit - d);
						changed = true;
						break;
					}
					cursor += motion * ((d - limit) / closing);
				}
			}
			if (!changed) break;
		}
		return false;
	}

	Array live_contacts(bool detected = false, bool diagnostics = false) const {
		Array states;
		PackedInt64Array handles;
		PackedVector3Array centers, positions;
		PackedFloat32Array strengths, maximum;
		PackedInt32Array kinds;
		PackedByteArray buried, airborne;
		for (int i = 0; i < ids.size(); ++i) {
			if (!ids[i] || (detected && (!sensor_visible(i) || (air_enabled && flights[i].carrier)))) continue;
			handles.push_back(ids[i]);
			centers.push_back(hit_center(i));
			positions.push_back(points[i]);
			airborne.push_back(air_kind(walkers[i].kind));
			strengths.push_back(walkers[i].hp);
			kinds.push_back(walkers[i].kind);
			maximum.push_back(walkers[i].max_hp);
			buried.push_back(walkers[i].buried);
			if (diagnostics) {
				const bool airborne_state = air_enabled && (air_kind(walkers[i].kind) ||
						flights[i].held || flights[i].dropping || flights[i].stun > 0);
				states.push_back(String(airborne_state ? flight_label(i) : mixed ? role_label(i) : "ground"));
			}
		}
		Array result;
		result.push_back(handles);
		result.push_back(centers);
		result.push_back(strengths);
		result.push_back(kinds);
		result.push_back(maximum);
		result.push_back(buried);
		result.push_back(airborne);
		result.push_back(positions);
		if (diagnostics) result.push_back(states);
		return result;
	}

	AABB bounds(int64_t id) const {
		const int i = resolve(id);
		if (i < 0 || walkers[i].buried) return AABB();
		const auto &surfaces = rig_for(i).surfaces;
		AABB box(hit_center(i), Vector3());
		for (int p = 0; p < int(surfaces.size()); ++p) {
			if (!part_visible(i, p)) continue;
			box.merge_with(part_pose(i,p).xform(surfaces[p].box));
		}
		return box;
	}

	Dictionary recon(int64_t id) const {
		Dictionary result;
		const int i = resolve(id);
		if (i < 0) return result;
		const Walker &w = walkers[i];
		const Anatomy &a = anatomy[w.kind];
		result["kind"] = w.kind;
		result["buried"] = w.buried;
		result["hp"] = w.hp;
		result["max_hp"] = w.max_hp;
		result["armor"] = body_protection(i);
		result["zones"] = a.zones;
		result["organ_hp"] = a.strength;
		result["leg_factor"] = w.leg_factor;
		const Route r = size_t(i) < routes.size() ? routes[i] : Route();
		PackedFloat64Array loss;
		loss.resize(a.zones.size());
		loss.fill(0);
		if (size_t(i) < injuries.size() && injuries[i].generation == id) {
			for (int j = 0; j < loss.size() && size_t(j) < injuries[i].loss.size(); ++j) loss[j] = injuries[i].loss[j];
		}
		PackedVector3Array path;
		const bool air = off_ground(i);
		result["off_ground"] = air;
		result["delivery"] = false;
		if (air) {
			const auto &f = flights[i];
			result["target"] = f.victim;
			result["delivery"] = w.kind == K_TRANSPORTER && f.passenger != 0;
			if (f.mode == FORMATION || (f.mode == LAUNCH && f.end)) {
				for (int j = f.leg; j >= 0 && j <= f.end && j < f.path.size(); ++j) path.push_back(f.path[j]);
			} else if (f.mode == DELIVERY && f.drop_leg >= 0) {
				for (int j = f.drop_leg; j < int(f.delivery.size()); ++j) path.push_back(f.delivery[j]);
			}
		} else {
			result["target"] = mixed && roles[i].victim ? roles[i].victim : r.target;
			for (int j = r.current; j < r.count; ++j) path.push_back(r.detour[j]);
			if (mixed && path.is_empty() && r.stage == INCOMING) {
				const auto &a = roles[i];
				for (int j = a.entry; j < a.path.size(); ++j) path.push_back(a.path[j]);
			}
		}
		if (path.is_empty() && (!air || air_kind(w.kind)) && w.destination.is_finite()) path.push_back(w.destination);
		result["loss"] = loss;
		result["path"] = path;
		result["stage"] = int(r.stage);
		result["wall"] = r.wall;
		result["gun"] = r.gun;
		result["searching"] = r.search > 0;
		return result;
	}

	PackedVector3Array dust(int cursor, int limit) const {
		PackedVector3Array result;
		for (int pass = 0; pass < 2; ++pass) {
			int ordinal = 0;
			for (int i = 0; i < ids.size() && result.size() < 2LL * limit; ++i) {
				if (!ids[i] || walkers[i].buried || ground_paused(i)) continue;
				if ((ordinal++ < cursor) != (pass == 1)) continue;
				result.push_back(points[i]);
				result.push_back(walkers[i].velocity);
			}
		}
		return result;
	}
