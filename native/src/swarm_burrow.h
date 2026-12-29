// The only body-free interval starts after the dig telegraph. A generation
// that has emerged (or spawned past the exit) cannot dig a second time.
	void burrow(int i, Order &order, double delta) {
		Walker &w = walkers[i];
		Role &a = roles[i];
		Route &r = routes[i];
		const RoleType &t = role_types[K_RAM];
		const Vector3 at = points[i];
		const real_t exit_z = t.pass_z + 1.f;
		if (a.state != DIGGING && a.state != UNDERGROUND) {
			if (r.stage != INCOMING && r.stage != FRONT && a.state != LINE_UP) return;
			if (at.z <= exit_z) { a.spent = true; return; }
			if (at.z > t.pass_z + t.length) return;
			a.state = DIGGING;
			a.left = MAX(0., t.dig - delta);
			a.victim = 0;
			w.action = DIG_RAM;
			r.current = r.count = 0;
			role_event(i, "dig", at, Vector3(), 0, 1.4);
		}
		order.engaged = true;
		order.direct = true;
		if (a.state == DIGGING) {
			w.action_phase = 1. - a.left / t.dig;
			if (a.left > 0) return;
			a.state = UNDERGROUND;
			w.buried = true;
			spacing_dirty = true;
		}
		const Vector3 end(CLAMP(at.x, -25.f, 25.f), at.y, exit_z);
		Vector3 next = at.move_toward(end, real_t(w.base_speed * t.factor * delta));
		Vector3 normal;
		if (!floor.march_floor(next, normal)) return;
		// march_floor seats the bottom sphere slightly below the sand datum.
		next.y += .04f + (STANDARD.z - STANDARD.y * .5f) - .001f;
		points[i] = next;
		w.destination = end;
		w.velocity = (next - at) / real_t(delta);
		w.moving = false;
		w.windup = 0;
		r.target = 0;
		if (a.plume.distance_squared_to(next) > .72f) {
			role_event(i, "plume", next);
			a.plume = next;
		}
		if (next.z <= exit_z + .05f) {
			a.spent = true;
			a.state = WALK;
			r.stage = FRONT;
			r.update = 0;
			w.buried = false;
			w.action = NORMAL;
			w.action_phase = 0;
			w.up = normal;
			w.next = tick;
			w.velocity = Vector3();
			order.goal = next;
			spacing_dirty = true;
			role_event(i, "dig", next, Vector3(), 0, 2.3);
		}
	}

	const RoleTarget *ram_victim(int i) const {
		for (int gate : {outer_gate, inner_gate}) {
			if (gate < 0 || size_t(gate + 2) >= role_scene.size()) continue;
			const RoleTarget &t = role_scene[gate + 2];
			if (t.live && points[i].z >= t.at.z - .12f) return &t;
		}
		return nearest_building(role_head(i), true);
	}

	Vector3 ram_contact(PhysicsDirectSpaceState3D *space, int i, const RoleTarget &target) {
		const Vector3 head = role_head(i);
		if (target.type != ROLE_WALL) return target.closest(head);
		const auto &t = role_types[K_RAM];
		const Section &s = sections[target.index];
		if (target.box.authored) {
			const Vector3 at = target.at + Vector3(0, walkers[i].aim_y, 0);
			Vector3 point;
			return first_obstacle(space, at + s.out * 2.8f, at - s.out * 2.2f, 1, &point) == target.id ? point : at;
		}
		const Vector3 p = target.local(head);
		const bool outside = p.z >= (s.gate ? 0.f : t.face - t.wall_depth * .5f);
		const real_t height = s.gate ? CLAMP(p.y, .64f, s.height - .60f) : .74f;
		if (s.gate && target.open)
			return target.global(Vector3(p.x >= 0 ? 1.74f : -1.74f, height, outside ? .53f : -.53f));
		const real_t face = s.gate ? t.gate_depth * .5f : t.face;
		const real_t depth = s.gate ? t.gate_depth : t.wall_depth;
		Vector3 contact = target.global(Vector3(CLAMP(p.x, -1.03f, 1.03f), height, outside ? face : face - depth));
		contact.x = CLAMP(contact.x, -t.pass_x, t.pass_x);
		return contact;
	}

	Vector3 ram_waypoint(Vector3 at, const RoleTarget &target, Vector3 contact) const {
		const auto &t = role_types[K_RAM];
		if (target.type == ROLE_WALL) {
			if (target.box.gate && at.z >= target.at.z - .20f) {
				if (std::abs(at.x) > 1.1f)
					return Vector3(0, at.y, MAX(perimeter_at(at.x) + 3.f, t.pass_z));
				return Vector3(CLAMP(contact.x, -1.f, 1.f), contact.y, contact.z);
			}
			if (target.box.authored) return contact + sections[target.index].out * .42f;
			if (std::abs(at.x - contact.x) > .44f) {
				const real_t lane = contact.z + (contact.z >= target.at.z ? 1.96f : -1.96f);
				const bool turn = std::abs(lane - at.z) > .25f && std::abs(at.z - contact.z) < 1.70f;
				return Vector3(turn ? at.x : contact.x, at.y, lane);
			}
			return contact;
		}
		const bool climb = target.type == ROLE_GUN && contact.y > 2.4f && at.y < 2.75f;
		if (at.z > layout[10].z + .18f && (contact.z < layout[10].z - .45f || climb)) {
			const Section *entry = nullptr;
			real_t best = INFINITY;
			for (const Section &s : sections) {
				if (s.blocking || s.outer) continue;
				const real_t cost = std::abs(s.at.x - at.x) + std::abs(s.at.x - contact.x);
				if (cost < best) { best = cost; entry = &s; }
			}
			if (entry) {
				const Vector3 mouth = entry->at + Vector3(0,0,1.1f);
				if (std::abs(at.x - mouth.x) > .36f && at.z > mouth.z - .55f) return mouth;
				return entry->at - Vector3(0,0,layout[3].y);
			}
		}
		if (climb) {
			const Section *ramp = nullptr;
			real_t best = INFINITY;
			for (const auto &gun : role_scene) {
				if (gun.ramp < 0 || gun.ramp >= int(sections.size()) || !sections[gun.ramp].blocking) continue;
				const real_t cost = std::abs(gun.at.x - contact.x);
				if (cost < best) { best = cost; ramp = &sections[gun.ramp]; }
			}
			if (ramp) {
				const Vector3 foot = ramp_point(*ramp, layout[10].x + .12f);
				if (std::abs(foot.x - at.x) > .32f || at.z < foot.z - .22f) return foot;
				return ramp_point(*ramp, t.landing - .4f);
			}
		}
		return contact;
	}

	void ram_action(PhysicsDirectSpaceState3D *space, int i, Order &order, double delta) {
		Role &a = roles[i];
		Walker &w = walkers[i];
		const auto &t = role_types[K_RAM];
		const Vector3 at = points[i];
		order.engaged = true;
		order.direct = true;
		const RoleTarget *victim = role_target(a.victim);
		if (!victim) {
			victim = ram_victim(i);
			a.victim = victim ? victim->id : 0;
			a.state = LINE_UP;
			w.action = NORMAL;
			w.action_phase = 0;
			if (!victim) return;
		}
		const Vector3 contact = ram_contact(space, i, *victim);
		const Vector3 offset = flat(contact - at);
		const real_t distance = offset.length();
		const bool level = std::abs(contact.y - role_head(i).y) < .88f;
		switch (a.state) {
			case RETREAT:
				if (distance < t.backup && level && a.left > 0) {
					order.goal = at - offset.normalized() * t.backup;
					order.fixed_heading = true;
					order.facing = offset;
					return;
				}
				break;
			case BRACING:
				order.facing = offset;
				w.action_phase = 1. - a.left / t.windup;
				if (a.left <= 0) {
					a.direction = offset.normalized();
					a.charge_speed = w.base_speed;
					a.state = CHARGING;
					a.left = 1.35;
					w.action = CHARGE_RAM;
					w.action_phase = 0;
				}
				return;
			case CHARGING:
				if (level && distance <= 1.53f && reachable(space, role_head(i), contact, *victim, 1)) {
					role_event(i, "ram", at, contact, victim->id, t.power, t.penetration);
					w.strike_left = layout[1].y;
				} else if (a.left > 0 && level) {
					w.action_phase = 1. - a.left / 1.35;
					a.charge_speed = Math::move_toward(a.charge_speed, t.charge * w.leg_factor, real_t(11. * delta));
					order.goal = at + a.direction * t.backup;
					order.charge = a.charge_speed;
					order.fixed_heading = true;
					return;
				}
				a.state = RETREAT;
				a.left = 1.45;
				w.action = NORMAL;
				w.action_phase = 0;
				return;
			default:
				if (!level || distance > t.backup || !reachable(space, role_head(i), contact, *victim, 1)) {
					order.goal = ram_waypoint(at, *victim, contact);
					return;
				}
		}
		a.state = BRACING;
		a.left = t.windup;
		w.action = BRACE_RAM;
		w.action_phase = 0;
	}
