// Needle bursts and both rock throwers use the same poses as hit testing.
// Only a committed shot is sent to the scene. The projectile owns its flight.
	bool quill_clear(PhysicsDirectSpaceState3D *space, const RoleTarget &t, Vector3 origin, Vector3 p) {
		const real_t d = origin.distance_squared_to(p), range = role_types[K_SHOOTER].range;
		return d > 4 && d <= range * range && reachable(space, origin, p, t);
	}

	Vector3 shot_target(int i, const RoleTarget &t) const {
		if (t.type == ROLE_CORE || t.type == ROLE_WALL) return t.closest(points[i] + Vector3(0,.87f,0));
		return t.aim;
	}

	const RoleTarget *shooter_victim(PhysicsDirectSpaceState3D *space, int i, Vector3 origin) {
		if (role_scene.empty()) return nullptr;
		if (routes[i].search > 0) {
			const auto &t = role_scene[0];
			return routes[i].visible && t.live && quill_clear(space, t, origin, t.aim) ? &t : nullptr;
		}
		const auto &spec = role_types[K_SHOOTER];
		const Vector3 center = role_head(i);
		const RoleTarget *selected = nullptr;
		real_t nearest = spec.range * spec.range;
		// Walls, turrets, construction, engineers, then core. Strictly closer
		// candidates preserve the authored order on ties.
		for (int n = 1; n < int(role_scene.size()); ++n) {
			const auto &t = role_scene[n + 1 == int(role_scene.size()) ? 1 : n + 1];
			if (!t.live || (t.box.gate && !t.blocking)) continue;
			const Vector3 p = shot_target(i, t);
			const real_t d = center.distance_squared_to(p);
			if (d < nearest && quill_clear(space, t, origin, p)) {
				nearest = d;
				selected = &t;
			}
		}
		return selected;
	}

	void finish_burst(int i) {
		Role &a = roles[i];
		const auto &t = role_types[K_SHOOTER];
		a.cooldown = a.quills < t.burst ? t.period : .18;
		a.left = 0;
		a.victim = 0;
		a.quills = 0;
		a.state = WALK;
		walkers[i].action = NORMAL;
		walkers[i].action_phase = 0;
		walkers[i].next = tick;
	}

	void quill_action(PhysicsDirectSpaceState3D *space, int i, Order &order, double delta) {
		Walker &w = walkers[i];
		Role &a = roles[i];
		const auto &t = role_types[K_SHOOTER];
		const Route &r = routes[i];
		if (a.state != BURST) {
			if (r.stage != INCOMING && r.stage != FRONT && r.stage != APPROACH && r.stage != INSIDE) return;
			if (a.cooldown > 0) {
				// Hold a clear firing lane between volleys. Close in if cover breaks the shot.
				if (r.visible && !role_scene.empty()) {
					const auto &player_target = role_scene[0];
					if (player_target.live && quill_clear(space, player_target, role_socket(i), player_target.aim)) {
						order.engaged = true;
						order.facing = flat(player_target.aim - points[i]);
					}
				}
				return;
			}
			const auto *victim = shooter_victim(space, i, role_socket(i));
			if (!victim) {
				a.cooldown = .18;
				return;
			}
			a.victim = victim->id;
			a.state = BURST;
			a.quills = t.burst;
			a.left = t.windup;
			w.action = AIM_NEEDLE;
			w.action_phase = 0;
			order.engaged = true;
			return;
		}

		order.engaged = true;
		const auto *victim = role_target(a.victim);
		if (!victim || (r.search > 0 && victim->type != ROLE_PLAYER) || (victim->type == ROLE_PLAYER && !r.visible)) {
			finish_burst(i);
			return;
		}
		Vector3 aim = shot_target(i, *victim);
		w.action_phase = 1. - a.left / t.windup;
		face_role(i, flat(aim - points[i]), delta);
		const Vector3 from = role_socket(i, a.quills);
		if (!quill_clear(space, *victim, from, aim)) {
			finish_burst(i);
			return;
		}
		if (a.left > 0) return;
		aim += victim->velocity * (from.distance_to(aim) * .70f / t.quill_speed);
		role_event(i, "quill", from, aim, victim->id);
		w.kick = layout[1].y;
		if (--a.quills > 0) a.left = t.gap;
		else finish_burst(i);
	}

	bool arc_clear(PhysicsDirectSpaceState3D *space, const RoleTarget &target, Vector3 from, Vector3 aim, Vector3 flight) {
		if (!from.is_finite()) return false;
		const double duration = flight.x + flat(aim - from).length() * flight.y;
		const Vector3 launch = (aim - from) / duration + Vector3(0, flight.z * duration * .5, 0);
		Vector3 last = from;
		for (int k = 1; k <= 8; ++k) {
			const double time = duration * k / 8.;
			const Vector3 next = from + launch * time - Vector3(0, flight.z * time * time * .5, 0);
			const int64_t hit = first_obstacle(space, last, next, 9);
			if (hit) return hit == target.id;
			last = next;
		}
		return true;
	}

	const RoleTarget *battery_target(Vector3 at) const {
		const real_t radius = role_types[K_CATAPULT].duel;
		real_t best = radius * radius;
		const RoleTarget *selected = nullptr;
		for (const RoleTarget &t : role_scene) {
			if (!t.live || !t.battery()) continue;
			const real_t d = at.distance_squared_to(t.at);
			if (d <= best) { selected = &t; best = d; }
		}
		return selected;
	}

	bool walk_clear(PhysicsDirectSpaceState3D *space, Vector3 from, Vector3 to) {
		const Vector3 lift(0,.63f,0);
		return from.distance_squared_to(to) < .04f || clear_line(space, from + lift, to + lift, 1);
	}

	static Vector3 estimated_release(Vector3 point, Vector3 aim) {
		return point + Vector3(0,1.72f,0) - flat(aim - point).normalized() * 1.34f;
	}

	// Test the authored sequence of firing lanes and nearby hideouts. Never
	// grant a covered shot when the actual release trajectory is interrupted.
	bool firing_position(PhysicsDirectSpaceState3D *space, int i, const RoleTarget &target, Vector3 aim, real_t range) {
		Role &a = roles[i];
		if (a.cooldown > 0) return false;
		a.cooldown = .65;
		const Vector3 at = points[i], up(0,1,0), lift(0,.76f,0);
		Vector3 toward = flat(aim - at).normalized();
		if (toward.is_zero_approx()) toward = -Basis(up, walkers[i].yaw).get_column(2);
		const Vector3 side = toward.cross(up);
		Vector3 fallback(INFINITY, INFINITY, INFINITY), normal;
		const Vector3 offsets[] = {Vector3(), side*2.1f, -side*2.1f, side*4.6f, -side*4.6f, toward*3.2f,
				-toward*2.5f, side*7.5f, -side*7.5f};
		const Vector3 hides[] = {-toward*3.4f, side*3.2f, -side*3.2f, -toward*5.2f+side*2.2f, -toward*5.2f-side*2.2f};
		for (const Vector3 &offset : offsets) {
			Vector3 candidate = at + offset;
			if (flat(aim - candidate).length_squared() > range * range || !floor.march_floor(candidate, normal) ||
					!arc_clear(space, target, estimated_release(candidate, aim), aim, role_types[K_CATAPULT].flight) ||
					!walk_clear(space, at, candidate)) continue;
			if (!fallback.is_finite()) fallback = candidate;
			if (!reachable(space, candidate + lift, aim, target, 1)) continue;
			for (const Vector3 &step : hides) {
				Vector3 hideout = candidate + step;
				if (floor.march_floor(hideout, normal) && walk_clear(space, at, hideout) && walk_clear(space, hideout, candidate) &&
						!reachable(space, hideout + lift, aim, target, 1)) {
					a.cover = hideout;
					a.firing = candidate;
					return true;
				}
			}
		}
		if (!fallback.is_finite() || flat(aim - at).length() >= range - 2.5f) return false;
		a.cover = Vector3(INFINITY, INFINITY, INFINITY);
		a.firing = fallback;
		return true;
	}

	void prepare_catapult(int i, Order &order) {
		Role &a = roles[i];
		Route &r = routes[i];
		if (r.stage == INCOMING && points[i].z < role_types[K_CATAPULT].duel + 32 && a.scan <= 0) {
			a.scan = .45;
			if (battery_target(points[i])) r.stage = FRONT;
		}
		// A visible player is a bombardment target. Only a lost contact
		// follows the ordinary last-seen-position pursuit.
		if (r.stage != INCOMING) order.pursue = !r.visible;
	}

	Vector3 catapult_lane(Vector3 at, Vector3 aim, real_t lane) const {
		const RoleType &t = role_types[K_CATAPULT];
		const Vector3 goal(CLAMP(aim.x, -12.f, 12.f), 0, MAX(layout[3].z + 3, aim.z + 7));
		const real_t pass = t.pass_z + lane;
		if (std::abs(at.x) <= t.pass_x + .22f || at.z < layout[10].z - .45f || std::abs(goal.x) > t.pass_x + .01f || goal.z >= pass) return goal;
		if (at.z < pass - .23f) return Vector3(at.x, at.y, pass);
		return Vector3(at.x > 0 ? t.pass_x : -t.pass_x, at.y, CLAMP(at.z, pass, pass + 1.4f));
	}

	void catapult_action(PhysicsDirectSpaceState3D *space, int i, Order &order, real_t lane, double delta) {
		Role &a = roles[i];
		Walker &w = walkers[i];
		const Vector3 at = points[i];
		const RoleType &t = role_types[K_CATAPULT];
		const Route &r = routes[i];
		const RoleTarget *victim = role_target(a.victim);
		const RoleTarget *preferred = r.visible && !role_scene.empty() && role_scene[0].live ? &role_scene[0] : nullptr;
		if (!preferred && r.search <= 0) {
			if (victim && victim->battery()) preferred = victim;
			else if (a.scan <= 0 || !victim) {
				preferred = battery_target(at);
				a.scan = .45;
			}
		}
		order.engaged = true;
		order.direct = true;
		if (!victim || (preferred && preferred != victim) || (victim->type == ROLE_PLAYER && !preferred)) {
			victim = preferred ? preferred : nearest_building(role_head(i), false);
			a.victim = victim ? victim->id : 0;
			a.cover = a.firing = Vector3(INFINITY,INFINITY,INFINITY);
			a.state = SEEK_COVER;
			w.action = NORMAL;
			w.action_phase = 0;
		}
		if (!victim) return;
		const Vector3 aim = victim->type == ROLE_GUN ? victim->aim : victim->at + Vector3(0,.9f,0);
		const real_t range = victim->battery() ? t.duel : t.range;
		switch (a.state) {
			case SCOOP:
				face_role(i, flat(aim - at), delta);
				if (a.left <= .58 * t.dig && w.action_phase < .42)
					role_event(i, "impact", at + Basis(Vector3(0,1,0), w.yaw).xform(Vector3(.39f,.07f,-1.02f)));
				w.action_phase = 1. - a.left / t.dig;
				if (a.left <= 0) {
					a.state = SLING;
					a.left = t.windup;
					w.action = THROW_ROCK;
					w.action_phase = 0;
				}
				break;
			case SLING: {
				face_role(i, flat(aim - at), delta);
				w.action_phase = 1. - a.left / t.windup;
				if (a.left > 0) break;
				const Vector3 from = role_socket(i);
				if (arc_clear(space, *victim, from, aim, t.flight)) {
					role_event(i, "rock", from, aim, victim->id);
					a.cooldown = t.period;
					a.state = WITHDRAW;
				} else a.state = SEEK_COVER;
				w.action = NORMAL;
				w.action_phase = 0;
				break;
			}
			case WITHDRAW:
				if (a.cover.is_finite() && flat(a.cover - at).length_squared() > .24f) order.goal = a.cover;
				else if (a.cooldown <= 0) a.state = ADVANCE;
				break;
			case ADVANCE:
				if (flat(a.firing - at).length_squared() > .36f) order.goal = a.firing;
				else if (arc_clear(space, *victim, estimated_release(at, aim), aim, t.flight)) {
					a.state = SCOOP;
					a.left = t.dig;
					w.action = DIG_ROCK;
					w.action_phase = 0;
				} else a.state = SEEK_COVER;
				break;
			default:
				if (flat(aim - at).length() < range + 10 && firing_position(space, i, *victim, aim, range))
					a.state = a.cover.is_finite() && flat(a.cover - at).length_squared() > .24f ? WITHDRAW : ADVANCE;
				else order.goal = catapult_lane(at, aim, lane);
				break;
		}
	}
