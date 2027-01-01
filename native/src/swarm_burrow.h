// The only body-free interval starts after the dig telegraph. A generation
// that has emerged (or spawned past the exit) cannot dig a second time.
	// Look for an exit only after reaching the original line. A crowded
	// rank can extend across the entire approach. Search the shoulders
	// and successive ranks farther from the walls. Never reserve a seat
	// or move the visible shell to a sample: dig to it at normal speed.
	int tunnel_searches = 0;
	void tunnel_lane(PhysicsDirectSpaceState3D *space, int i, Vector3 at) {
		Pocket &s = routes[i].slide;
		if (tick < s.check || tunnel_searches >= 4) return;
		++tunnel_searches;
		s.check = tick + 9 + i % 5;
		const auto &t = role_types[K_RAM];
		const real_t span = role_capsule(i).x + .05f;
		const real_t edge = MAX(25.f,t.pass_x - role_capsule(i).x);
		const int side = at.x < 0 ? -1 : 1;
		// Check one row per search. A surface that was previously full
		// can reopen before the next circuit of the approach.
		const real_t z = t.pass_z + 1.f + (s.attempt++ % 12) * t.shape.y;
		int probes = 0;
		// If another ram takes a seat, continue up the near shoulder
		// instead of digging across the whole formation and back.
		for (int k = 0; k * span <= MAX(8.f,edge - std::abs(at.x)); ++k) {
			for (int sign : {side, -side}) {
				if (sign != side && (!k || k * span > 8.f)) continue;
				Vector3 point(at.x + sign * k * span, at.y, z), up;
				if (std::abs(point.x) > edge || !density_clear(i,point)) continue;
				if (!floor.march_floor(point,up) || up.y < .707107f || !density_clear(i,point)) continue;
				if (++probes > 3) return;
				if (density_spawn_rock(space,i,point)) continue;
				s.anchor = point;
				return;
			}
		}
	}

	void burrow(PhysicsDirectSpaceState3D *space, int i, Order &order, double delta) {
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
			r.slide = Pocket{};
			r.slide.anchor = Vector3(CLAMP(at.x,-25.f,25.f),at.y,exit_z);
			density_remove(i);
			spacing_dirty = true;
		}
		const Vector3 end(r.slide.anchor.x, at.y, r.slide.anchor.z);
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
		if (next.z <= exit_z + .05f || r.slide.check) {
			// A newly cleared strip can release a ram in transit too.
			// The horizontal position never changes during emergence.
			if (tick < r.slide.retry) return;
			Vector3 seat = next;
			if (!density_clear(i,next) || !seat_body(space,i,seat,.30f,.62f) ||
					!density_clear(i,seat) || density_spawn_rock(space,i,seat,true)) {
				w.up = normal;
				if (flat(end-next).length_squared() < .05f*.05f) tunnel_lane(space,i,next);
				r.slide.retry = tick + 3 + i % 3;
				return;
			}
			next = seat;
			points[i] = next;
			density_place(i,next);
			r.slide = Pocket{};
			a.spent = true;
			a.state = WALK;
			r.stage = FRONT;
			r.update = 0;
			w.buried = false;
			w.action = NORMAL;
			w.action_phase = 0;
			w.next = tick;
			w.velocity = Vector3();
			order.goal = next;
			spacing_dirty = true;
			role_event(i, "dig", next, Vector3(), 0, 2.3);
		}
	}

	const RoleTarget *ram_gate(int i) const {
		for (int gate : {outer_gate, inner_gate}) {
			if (gate < 0 || size_t(gate + 2) >= role_scene.size()) continue;
			const RoleTarget &t = role_scene[gate + 2];
			if (t.live && points[i].z >= t.at.z - .12f) return &t;
		}
		return nullptr;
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

	bool ram_in_passage(Vector3 at) const {
		return outer_gate >= 0 && std::abs(at.x) <= 1.8f &&
				at.z <= sections[outer_gate].at.z + 2.45f && at.z > layout[9].z + .06f;
	}

	const Section *ram_ramp(Vector3 contact) const {
		const Section *ramp = nullptr;
		real_t best = INFINITY;
		for (const auto &gun : role_scene) {
			if (gun.ramp < 0 || gun.ramp >= int(sections.size()) || !sections[gun.ramp].blocking) continue;
			const real_t cost = std::abs(gun.at.x - contact.x);
			if (cost < best) { best = cost; ramp = &sections[gun.ramp]; }
		}
		return ramp;
	}

	bool ram_approach_clear(PhysicsDirectSpaceState3D *space, int i, const RoleTarget &target) {
		const Vector3 head = role_head(i);
		const Vector3 contact = ram_contact(space,i,target);
		const Vector3 line = flat(contact - head);
		if (std::abs(contact.y - head.y) >= .88f) {
			if (target.type != ROLE_GUN || contact.y <= 2.4f || points[i].y >= 2.75f || ram_in_passage(points[i])) return false;
			const Section *ramp = ram_ramp(contact);
			return ramp && clear_line(space,head,ramp_point(*ramp,layout[10].x + .12f) + Vector3(0,.55f,0),9);
		}
		// A nearby exposed face can still be struck from the passage.
		// Beyond charge range the side wings are behind retaining walls.
		if (line.length() <= role_types[K_RAM].backup) return reachable(space,head,contact,target,1);
		if (ram_in_passage(points[i]) && std::abs(contact.x) > 1.8f) return false;
		if (!reachable(space,head,contact,target)) return false;
		const Vector3 edge = line.normalized().cross(Vector3(0,1,0)) * role_capsule(i).x;
		return reachable(space,head + edge,contact + edge,target) &&
				reachable(space,head - edge,contact - edge,target);
	}

	const RoleTarget *ram_victim(PhysicsDirectSpaceState3D *space, int i) {
		// Same order and height penalty as nearest_building. The core
		// has a supported route up the gate ramp even without a direct ray.
		const Vector3 head = role_head(i);
		// In the central file a preceding ram can finish the breach
		// while this one is still emerging. Do not turn broadside
		// across the queue to attack the rear of a side wall.
		if (gallery_breached() && std::abs(head.x) <= 1.8f &&
				head.z <= role_types[K_RAM].pass_z + 1.1f && head.z > layout[9].z &&
				role_scene.size() > 1 && role_scene[1].live)
			return &role_scene[1];
		const RoleTarget *best = nullptr;
		real_t cost = INFINITY;
		for (const RoleTarget &t : role_scene) {
			if (!t.live || t.type == ROLE_PLAYER || t.type == ROLE_ROBOT || t.defender()) continue;
			real_t d = head.distance_squared_to(t.closest(head));
			if (t.type == ROLE_GUN) {
				const real_t rise = MAX(0.f,t.at.y - head.y);
				d += 2 * rise * rise;
			}
			if (d >= cost || (t.type != ROLE_CORE && !ram_approach_clear(space,i,t))) continue;
			best = &t;
			cost = d;
		}
		return best;
	}

	Vector3 ram_waypoint(PhysicsDirectSpaceState3D *space, int i, Vector3 at, const RoleTarget &target, Vector3 contact) {
		const auto &t = role_types[K_RAM];
		if (target.type == ROLE_WALL) {
			if (target.box.gate && at.z >= target.at.z - .20f) {
				if (std::abs(at.x) > 1.1f && !ram_in_passage(at))
					return Vector3(CLAMP(at.x, -.82f, .82f), at.y, MAX(perimeter_at(at.x) + 3.f, t.pass_z));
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
		// A breach on either wing can end at the foot of the terrace.
		// Return round the outline, then keep the shell between the rails
		// until the entire ramp has been traversed.
		if (target.type == ROLE_CORE && inner_gate >= 0 && outer_gate >= 0) {
			Route &r = routes[i];
			const real_t lane = CLAMP(at.x,-.64f,.64f);
			// A ram may be beside the jamb when the inner leaves break.
			// Align its nose in the buffer before passing the inner sill.
			if (ram_in_passage(at) && at.z > sections[inner_gate].at.z + .5f && std::abs(at.x) > .84f)
				return Vector3(lane,at.y,MAX(at.z - .75f,sections[inner_gate].at.z + 1.5f));
			if ((at.z >= sections[inner_gate].at.z - .20f || at.y < layout[4].y - .85f) &&
					std::abs(at.x) > (r.stage == TRANSIT ? 1.13f : 1.8f)) {
				if (r.stage != TRANSIT) {
					r.stage = TRANSIT;
					r.breach = -1;
					r.waypoint = 0;
				}
				return transit_point(space,i,at,lane);
			}
			if (r.stage == TRANSIT) r.stage = FRONT;
			// A long shell turns only once the rear cap has cleared
			// the rail. The pose origin is offset towards the head.
			const Vector4 body = role_capsule(i);
			const real_t top = layout[9].z - body.y * .5f - body.w - .10f;
			if (at.z > top + .06f && std::abs(at.x) <= 1.8f) {
				const real_t z = std::abs(at.x) > .82f ? MAX(at.z - 1.35f,top) : top;
				return Vector3(lane,at.y,z);
			}
			return around_warehouse(at,contact);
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
				const real_t lane = entry->gate ? CLAMP(at.x,-.82f,.82f) : entry->at.x;
				const Vector3 mouth(lane,entry->at.y,entry->at.z + 1.1f);
				if (std::abs(at.x - mouth.x) > .36f && at.z > mouth.z - .55f) return mouth;
				return Vector3(lane,entry->at.y,entry->at.z - layout[3].y);
			}
		}
		if (climb) {
			const Section *ramp = ram_ramp(contact);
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
		Route &r = routes[i];
		if (inner_gate >= 0 && std::abs(at.x) <= 1.5f && at.z <= sections[inner_gate].at.z - 2.2f) {
			r.stage = INSIDE;
			r.wall = inner_gate;
			r.past = true;
		}
		const RoleTarget *victim = role_target(a.victim);
		const RoleTarget *gate = ram_gate(i);
		// Recheck the route during approach only. Do not restart a
		// windup, charge or retreat while its target is still alive.
		if (victim && a.state == LINE_UP) {
			if (gate && gate != victim) victim = nullptr;
			else if (!gate && victim->type != ROLE_CORE && a.scan <= 0) {
				a.scan = .44;
				if (!ram_approach_clear(space,i,*victim)) victim = nullptr;
			}
		}
		if (!victim) {
			victim = gate ? gate : ram_victim(space,i);
			a.victim = victim ? victim->id : 0;
			a.scan = .44;
			r.current = r.count = 0;
			if (r.stage == TRANSIT) r.stage = FRONT;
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
					order.goal = ram_waypoint(space, i, at, *victim, contact);
					return;
				}
		}
		a.state = BRACING;
		a.left = t.windup;
		w.action = BRACE_RAM;
		w.action_phase = 0;
	}
