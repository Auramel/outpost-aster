// Inside AsterSwarmMarch. The detached reference supplies the hinges, local
// meshes and signed scales. Only joint angles change during modular flight.
	enum AirJoint {
		FUSELAGE, ABDOMEN, STYLET, JAW_L, JAW_R, FEET_L, FEET_R, MEMBRANE_L, MEMBRANE_R,
		CLAW = 9, FINGER = 13, HIND_L = 17, HIND_R, JOINT_COUNT
	};
	struct WingPose {
		int64_t generation = 0;
		double seconds = 0, stroke = 0;
		real_t heading = 0, bank = 0, tuck = 0, aim = 0, spread = 1, tempo = 0, lag = 0;
		Vector2 grip, curl;
		Vector3 offset, body, tail, wing[2];
		Transform3D joints[JOINT_COUNT];
	};
	std::vector<WingPose> wing_poses;

	bool rig_wings(Rig &r, int kind, const Dictionary &source) {
		const int n = int(r.surfaces.size());
		if (kind == K_THUNDERWING) {
			const PackedStringArray keys = species_data[kind].get("keys", PackedStringArray());
			const int right = keys.find("wingR");
			if (right >= 0 && right < 63) r.right_wing = uint64_t(1) << right;
			r.eggs = source.get("eggs", PackedInt32Array());
			r.warning = source.get("warning", Variant());
			if (r.eggs.size() != 12 || r.warning.is_null()) return false;
			uint64_t assigned = 0;
			for (int j = 0; j < r.eggs.size(); ++j) {
				const int egg = r.eggs[j];
				if (egg < 0 || egg >= n || !r.masks[egg] || (assigned & r.masks[egg])) return false;
				assigned |= r.masks[egg];
			}
			return true;
		}
		const Array meshes = source.get("meshes", Array());
		r.hinges = source.get("joints", PackedInt32Array());
		r.mounts = source.get("mounts", PackedVector3Array());
		const int authored = r.mounts.size();
		if (r.hinges.size() != n || meshes.size() != n ||
				authored != (kind == K_TRANSPORTER ? HIND_L : CLAW)) return false;
		r.mounts.resize(JOINT_COUNT);
		for (int j = 0; j < n; ++j) {
			const int joint = r.hinges[j];
			if (joint < 0 || joint >= authored || meshes[j].get_type() != Variant::TRANSFORM3D) return false;
			Transform3D mesh = meshes[j];
			if (joint == MEMBRANE_R) r.right_wing |= r.masks[j];
			// Give the trailing panel its own rotation about its R2 attachment.
			// The wing pair still shares one damage mask and both signed scales.
			real_t offset = 0;
			if ((joint == MEMBRANE_L || joint == MEMBRANE_R) && r.part_names[j] == "hindwing") {
				const int rear = HIND_L + joint - MEMBRANE_L;
				r.mounts.set(rear, r.mounts[joint] + mesh.origin);
				r.hinges.set(j, rear);
				offset = mesh.origin.length();
				mesh.origin = Vector3();
			}
			r.meshes.push_back(mesh);
			// A conservative swept sphere for all rotations, nested mounts,
			// sac dilation and recoil. Precise queries still test posed triangles.
			const AABB box = mesh.xform(r.surfaces[j].box);
			real_t radius = box.position.abs().max(box.get_end().abs()).length();
			if (kind == K_KAMIKAZE && joint == ABDOMEN) radius *= 1.125f;
			if (joint == STYLET) radius += r.mounts[ABDOMEN].length();
			if (joint >= FINGER) radius += r.mounts[CLAW + joint - FINGER].length();
			r.reach = MAX(r.reach, radius + offset + r.mounts[joint].length() + .10f);
		}
		return r.right_wing && (kind != K_FLYER || (r.socket >= 0 && r.hinges[r.socket] == STYLET));
	}

	// Lag the hull behind steering. A rate target avoids accumulating the
	// same turn or aim every tick. Beat speed is integrated separately so
	// changing lift or dropping cargo cannot restart a stroke.
	void wing_step(int i, double delta) {
		Walker &w = walkers[i];
		const Rig &r = rig_for(i);
		if (size_t(i) >= flights.size() || r.surfaces.empty()) return;
		if (i >= int(wing_poses.size())) wing_poses.resize(walkers.size());
		WingPose &p = wing_poses[i];
		const Flight &f = flights[i];
		const bool hornet = w.kind == K_FLYER;
		const bool carrier = w.kind == K_TRANSPORTER;
		const bool bomber = w.kind == K_THUNDERWING;
		const bool holding = carrier && has_load(i);
		if (p.generation != ids[i]) {
			p = WingPose();
			p.generation = ids[i];
			p.heading = w.yaw;
			p.stroke = w.phase * 7.5;
			p.tempo = (hornet ? 39.f : carrier ? 29.f : 44.f) * (1.f + .035f * std::sin(f.angle));
		}
		w.phase += delta * 5.2;
		const double phase = w.phase;
		p.seconds = phase / 5.2;
		const real_t dt = delta;
		const real_t turn = std::remainder(w.yaw - p.heading, Math_TAU);
		p.heading = w.yaw;
		const real_t follow = 1.f - std::exp(-dt * (bomber ? 4.5f : carrier ? 7.f : 10.f));
		if (dt > 0) p.bank = Math::lerp(p.bank, CLAMP(turn / dt * .095f, -.35f, .35f), follow);
		const Vector3 lateral(std::cos(w.yaw), 0, -std::sin(w.yaw));
		const real_t impact = w.recoil.x * (w.flinch / .16f);
		const real_t bank = p.bank + CLAMP(lateral.dot(w.velocity) * .035f, -.2f, .2f) + impact * .14f;
		const real_t climb = CLAMP(w.velocity.y * .05f, -.35f, .29f);
		const real_t strike = Math::smoothstep(0.f, layout[1].y, w.strike_left);
		if (bomber) {
			// Keep the authored phase difference of the four membranes.
			// The keel dips towards the next cradle just before release.
			const real_t load = f.mode == BOMBING ? 1.f - Math::smoothstep(0.f, .23f, real_t(f.left)) : 0.f;
			const real_t roll = .55f * bank + .026f * std::sin(p.seconds * 2.2) + (f.egg % 2 ? -.06f : .06f) * load;
			p.body.z = Math::lerp(p.body.z, roll, follow);
			p.body.x = Math::lerp(p.body.x, .66f * climb + .12f * load - .14f * strike, follow);
			return;
		}

		const bool waiting = f.mode == LAUNCH && f.launch_wait > 0;
		p.spread = Math::move_toward(p.spread, waiting ? 0.f : 1.f, dt * 8.f);
		p.tuck = Math::move_toward(p.tuck, f.mode == DIVE ? 1.f : 0.f, dt * 5.f);
		const real_t tuck = Math::smoothstep(0.f, 1.f, p.tuck);
		const real_t lift = MAX(0.f, climb) + (holding ? .26f : 0.f);
		p.stroke += delta * p.tempo * (1.f + lift * .3f) * p.spread;
		// Blend out of the R2 starting pose. A quicker power stroke traces
		// a loop in side view. The leading edge rolls as the stroke reverses.
		const real_t flight = Math::smoothstep(0.f, .15f, real_t(f.clock));
		const real_t height = std::sin(p.stroke);
		const real_t rate = std::cos(p.stroke) * flight * p.spread;
		const real_t swing = Math::lerp(-.65f, height * (1.f - .18f * rate) * f.wing_factor, p.spread);
		const real_t bob = std::sin(phase);
		p.offset = Vector3(hornet ? impact * .065f : 0.f, bob * .038f - swing * .017f, 0);
		if (hornet) {
			if (f.mode == NEEDLE)
				p.aim = Math::smoothstep(0.f, .72f, real_t(1. - f.left / air_specs[w.kind].needle_aim));
			else p.aim *= std::exp(-dt * 14.f);
		}
		p.body.x = Math::lerp(p.body.x, climb + .13f * p.aim - .16f * strike - .09f * tuck, follow);
		p.body.z = Math::lerp(p.body.z, carrier ? .6f * bank : bank, follow);
		p.tail = Vector3(.10 * std::sin(phase - .8) - .30f * p.body.x + strike * .48f,
				.06 * std::sin(phase * .68) - .6f * p.bank, 0);
		const Vector3 *mount = r.mounts.ptr();
		auto *j = p.joints;
		if (hornet) {
			p.tail.x += .39f * tuck;
			p.tail = p.tail.lerp(Vector3(.68f, 0, 0), p.aim);
		}
		j[ABDOMEN] = Transform3D(Basis::from_euler(p.tail), mount[ABDOMEN]);
		if (hornet) {
			const Vector3 rest(.12 * std::sin(phase - 1.04) + .21f * tuck, -.37f * p.bank, 0);
			const Vector3 needle = rest.lerp(Vector3(-.96f, 0, 0), p.aim * p.aim);
			j[STYLET] = j[ABDOMEN] * Transform3D(Basis::from_euler(needle), mount[STYLET]);
		} else if (!carrier) {
			// Inflate across the sac while keeping its neck close to the hull.
			const real_t pulse = .045 * std::sin(phase * 2.8) + .07f * tuck;
			j[ABDOMEN].basis = j[ABDOMEN].basis.scaled_local(Vector3(1 + pulse, 1 + pulse, 1 + .32f * pulse));
		}
		const real_t brace = w.windup > 0 ? 1.f - Math::smoothstep(0.f, layout[1].x, w.windup) : 0.f;
		const real_t open = Math::lerp(.10f + .14f * swing, .12f + .06f * bob + .45f * brace, flight);
		const real_t pitch = .035 * std::sin(phase * 1.23) + open * .087;
		const real_t yaw = -.10f - open * .26f + strike * .20f;
		p.lag = rate * (1.f - tuck * .8f);
		const real_t sweep = (carrier ? .18f : .13f) * rate;
		const real_t span = (hornet ? .56f : .58f) + lift * .14f - tuck * (hornet ? .25f : .08f);
		for (int k = 0; k < 2; ++k) {
			const real_t side = k ? 1.f : -1.f;
			j[JAW_L+k] = Transform3D(Basis::from_euler(Vector3(pitch, side * yaw, 0)), mount[JAW_L+k]);
			if (!carrier) {
				const real_t rest = -side * bob * .16f + .035f * swing;
				const real_t trail = -.12f - .17f * tuck - .24f * p.body.x + .21f * brace - side * .14f * p.bank;
				const real_t angle = Math::lerp(rest, trail, flight * .85f);
				j[FEET_L+k] = Transform3D(Basis(Vector3(1,0,0), angle), mount[FEET_L+k]);
			}
			Vector3 &wing = p.wing[k];
			wing = Vector3(.055f * swing - .18f * rate, side * (.08f * swing - sweep),
					side * (.20f + swing * span) - p.bank * .30f);
			if (hornet) {
				wing.x += .11f * tuck + .035 * std::sin(p.stroke * 2. - side * .7);
				wing.y -= side * tuck * .24f;
			} else if (!carrier) {
				wing.y -= side * tuck * .84f;
				wing.z *= 1.f - .78f * tuck;
			}
			position_membranes(p, mount, k);
		}
		if (carrier) {
			const real_t curl = holding ? -.36f : f.mode == PICKUP ? .25f : .08f;
			position_claws(p, mount, holding ? -.12f : .28f, curl, dt);
		}
	}

	static void position_membranes(WingPose &p, const Vector3 *mount, int k) {
		const real_t side = k ? 1.f : -1.f;
		const Vector3 lag(.045f * p.lag, .05f * side * p.lag, -.16f * side * p.lag);
		auto &front = p.joints[MEMBRANE_L+k];
		front = Transform3D(Basis::from_euler(p.wing[k]), mount[MEMBRANE_L+k]);
		const Vector3 origin = front.xform(mount[HIND_L+k] - mount[MEMBRANE_L+k]);
		p.joints[HIND_L+k] = Transform3D(Basis::from_euler(p.wing[k] + lag), origin);
	}

	// The forelegs take the weight first. Keep both pairs firmly closed on
	// the authored seat once the hindlegs have caught up.
	static void position_claws(WingPose &p, const Vector3 *mount, real_t grip, real_t curl, real_t dt) {
		for (int pair = 0; pair < 2; ++pair) {
			const real_t follow = 1.f - std::exp(-dt * (pair ? 9.f : 15.f));
			p.grip[pair] = Math::lerp(p.grip[pair], grip, follow);
			p.curl[pair] = Math::lerp(p.curl[pair], curl, follow);
			for (int k = pair; k < 4; k += 2) {
				const real_t side = k < 2 ? -1.f : 1.f;
				p.joints[CLAW+k] = Transform3D(Basis(Vector3(0,0,1), side * p.grip[pair]), mount[CLAW+k]);
				p.joints[FINGER+k] = p.joints[CLAW+k] * Transform3D(Basis(Vector3(0,0,1), side * p.curl[pair]), mount[FINGER+k]);
			}
		}
	}

	void wing_fall(int i, double delta) {
		if (i >= int(wing_poses.size())) return;
		WingPose &p = wing_poses[i];
		const Walker &w = walkers[i];
		const Rig &r = rig_for(i);
		if (w.kind == K_KAMIKAZE) return;
		const real_t side = w.missing & r.right_wing ? -1.f : 1.f;
		const real_t dt = delta;
		const real_t settle = 1.f - std::exp(-dt * (w.airborne ? 5.f : 14.f));
		p.body.z = Math::lerp(p.body.z, side * 1.4f, settle);
		if (w.kind == K_THUNDERWING) {
			p.body.x = Math::lerp(p.body.x, w.airborne ? -.32f : 0.f, settle);
			// Coast through the last partial stroke, then stop completely.
			if (w.airborne) p.seconds += .2 * p.spread * settle;
			p.spread *= 1.f - settle;
			return;
		}
		p.body.x = Math::lerp(p.body.x, w.airborne ? -.66f : 0.f, settle);
		const Vector2 support = w.kind == K_TRANSPORTER ? Vector2(.53f,.86f) : Vector2(.245f,.54f);
		const real_t y = Math::lerp(support.x, support.y, std::abs(p.body.x) / .66f);
		p.offset = Vector3(.8f * side, y, 0) * (std::abs(p.body.z) / 1.4f);
		p.tail.x = Math::lerp(p.tail.x, .48f, settle);
		p.tail.y = Math::lerp(p.tail.y, 0.f, settle);
		const Transform3D tail(Basis::from_euler(p.tail), r.mounts[ABDOMEN]);
		if (w.kind == K_FLYER) p.joints[STYLET] = tail * p.joints[ABDOMEN].inverse() * p.joints[STYLET];
		else position_claws(p, r.mounts.ptr(), -.19f, -.48f, dt);
		p.joints[ABDOMEN] = tail;
		p.lag *= 1.f - settle;
		for (int k = 0; k < 2; ++k) {
			const real_t end = k ? (side < 0 ? -1.9f : -1.f) : (side > 0 ? 1.9f : 1.f);
			p.wing[k] = p.wing[k].lerp(Vector3(0, k ? -.32f : .32f, end), settle);
			position_membranes(p, r.mounts.ptr(), k);
		}
	}

	Transform3D wing_root(int i) const {
		const Walker &w = walkers[i];
		const Transform3D root(Basis(Vector3(0,1,0), w.yaw), w.detailed ? w.corpse : points[i]);
		// The sac ruptures at the contact point. There is no falling hull.
		if (w.detailed && w.kind == K_KAMIKAZE) return root;
		if (i >= int(wing_poses.size()) || (ids[i] && wing_poses[i].generation != ids[i])) return root;
		const WingPose &p = wing_poses[i];
		return root * Transform3D(Basis::from_euler(p.body), p.offset);
	}

	Vector3 needle_socket(int i) const {
		const int part = rig_for(i).socket;
		if (part < 0 || !part_visible(i, part)) return Vector3(INFINITY, INFINITY, INFINITY);
		return part_pose(i, part).xform(Vector3(0, .038f, -.889f));
	}

	uint64_t egg_mask(int i, int egg) const {
		const Rig &r = rig_for(i);
		return egg >= 0 && egg < r.eggs.size() ? r.masks[r.eggs[egg]] : 0;
	}

	Vector3 egg_socket(int i, int egg) const {
		const auto &eggs = rig_for(i).eggs;
		if (egg < 0 || egg >= eggs.size() || !part_visible(i, eggs[egg])) return Vector3(INFINITY, INFINITY, INFINITY);
		return part_pose(i, eggs[egg]).origin;
	}
