// A Bastion protects a neighbour by interposing its real body. No aura or
// damage modifier is applied. Spatial queries use the same slots as shots.
	template<class Visit>
	void role_neighbors(Vector3 at, real_t radius, Visit visit_one) const {
		if (indexed) visit(at, at, radius + .6f, visit_one);
		else for (int j = 0; j < ids.size(); ++j) if (ids[j]) visit_one(j);
	}

	void assign_screen(int i) {
		Role &a = roles[i];
		const RoleType &t = role_types[K_TANK];
		a.scan = .32;
		a.guard = a.gun = 0;
		const Vector3 at = points[i];
		if (routes[i].stage > FRONT || at.z > 130 || at.z < 30) return;
		real_t best = t.guard * t.guard;
		int ally = -1;
		role_neighbors(at, t.guard, [&](int j) {
			if ((walkers[j].kind != K_RIPPER && walkers[j].kind != K_SHOOTER) || points[j].z <= at.z || walkers[j].airborne) return;
			const real_t d = points[j].distance_squared_to(at);
			if (d < best) { ally = j; best = d; }
		});
		if (ally < 0) return;
		a.guard = ids[ally];
		best = INFINITY;
		for (const RoleTarget &gun : role_scene) {
			if (!gun.live || (gun.gun != 0 && gun.gun != 1)) continue;
			const real_t d = points[ally].distance_squared_to(gun.at);
			if (d <= gun.detection * gun.detection && d < best) {
				a.gun = gun.id;
				best = d;
			}
		}
	}

	void screen_swarm(int i, Order &order) {
		const Role &a = roles[i];
		const int ally = resolve(a.guard);
		const auto *gun = role_target(a.gun);
		Walker &w = walkers[i];
		w.action = NORMAL;
		if (ally < 0 || !gun || walkers[ally].airborne || routes[i].stage > FRONT) return;
		w.action = SHIELD;
		const Vector3 at = points[i];
		if (order.goal.z >= at.z - 5) return;
		const Vector3 behind = points[ally], line = flat(gun->at - behind).normalized();
		const real_t x = behind.x + line.x * role_types[K_TANK].offset;
		order.goal = Vector3(at.x + CLAMP(x - at.x, -1.6f, 1.6f), order.goal.y, at.z - 2.f);
	}

	// Open leaves still leave their liners in place. A full-size
	// heavy column can use the axis once both frames are gone.
	bool gallery_breached() const {
		return inner_gate >= 0 && outer_gate >= 0 &&
				sections[inner_gate].destroyed && sections[outer_gate].destroyed;
	}

	int assault_wall(real_t x, bool outer, bool heavy) const {
		if (!heavy || gallery_breached()) return choose_wall(x, outer, costs);
		int selected = -1;
		real_t best = INFINITY;
		for (int j = 0; j < costs.size(); ++j) {
			const auto &s = sections[j];
			if (s.outer != outer) continue;
			const real_t score = std::abs(x - s.at.x) + costs[j].y + (s.gate && !s.blocking ? 70.f : 0.f);
			if (score < best) { selected = j; best = score; }
		}
		return selected;
	}

	void push_swarm(PhysicsDirectSpaceState3D *space, int i) {
		const auto &t = role_types[K_CRUSHER];
		const Vector3 at = points[i];
		const Basis basis(Vector3(0,1,0), walkers[i].yaw);
		const Vector3 forward = -basis.get_column(2), right = basis.get_column(0);
		role_neighbors(at, t.push_radius, [&](int j) {
			const Walker &other = walkers[j];
			if (other.buried || other.airborne ||
					(other.kind != K_RIPPER && other.kind != K_RAM && other.kind != K_SHOOTER && other.kind != K_CATAPULT)) return;
			const Vector3 offset = points[j] - at;
			if (std::abs(offset.y) > 1.6f || offset.dot(forward) < 0 || offset.length_squared() >= t.push_radius * t.push_radius) return;
			const Vector3 side = offset.dot(right) >= 0 ? right : -right;
			// Sweep the shove in supported substeps, including an intervening
			// wall. Moving an ally must not advance its timers or launch a hit.
			real_t remaining = t.push_speed * t.push_period;
			while (remaining > .0001f) {
				const real_t distance = MIN(.085f, remaining);
				const Vector3 motion = shield_motion(j, points[j], side * distance, i);
				if (motion.dot(side) <= 0) break;
				Vector3 end = points[j] + motion;
				const Vector3 up = walkers[j].up;
				if (!body_step(space, j, points[j], end, nullptr) || !density_clear(j,end)) {
					walkers[j].up = up;
					break;
				}
				points[j] = end;
				density_place(j,end);
				remaining -= distance;
			}
			walkers[j].next = tick;
		});
	}

	void crusher(PhysicsDirectSpaceState3D *space, int i, Order &order, double delta) {
		Role &a = roles[i];
		Walker &w = walkers[i];
		const RoleType &t = role_types[K_CRUSHER];
		const Route &r = routes[i];
		const Vector3 at = points[i];
		if (!a.enraged && w.hp <= w.max_hp * t.rage_hp) {
			a.enraged = true;
			role_event(i, "impact", at);
		}
		w.action = a.enraged ? RAGE : NORMAL;
		if (order.confined) return;
		if (a.scan <= 0) {
			a.scan = t.push_period;
			push_swarm(space, i);
		}
		if (role_disabled(i)) return;
		if (a.state == CRUSHER_THROW) {
			order.engaged = true;
			face_role(i, flat(a.aim - at), delta);
			w.action = LIFT_ROCK;
			w.action_phase = 1. - a.left / t.windup;
			if (a.left > 0) return;
			const Vector3 from = role_socket(i);
			const RoleTarget *victim = role_target(a.victim);
			if (victim && arc_clear(space, *victim, from, a.aim, t.flight)) {
				role_event(i, "rock", from, a.aim, victim->id);
				w.kick = layout[1].y;
			}
			a.cooldown = t.period;
			a.state = WALK;
			a.victim = 0;
			w.action = a.enraged ? RAGE : NORMAL;
			w.action_phase = 0;
			return;
		}
		if (a.cooldown > 0 || r.target || r.stage > FRONT || at.z > t.range + 32) return;
		a.cooldown = .45;
		const int wall = assault_wall(at.x, !r.past, true);
		if (wall < 0 || size_t(wall+2) >= role_scene.size()) return;
		const RoleTarget &victim = role_scene[wall+2];
		if (!victim.live || !victim.blocking) return;
		const Vector3 aim = victim.closest(role_head(i));
		const real_t distance = flat(aim - at).length();
		if (distance < t.min_throw || distance > t.range) return;
		a.state = CRUSHER_THROW;
		a.victim = victim.id;
		a.aim = aim;
		a.left = t.windup;
		w.action = LIFT_ROCK;
		w.action_phase = 0;
		order.engaged = true;
	}

#include "swarm_bodies.h"
