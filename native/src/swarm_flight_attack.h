// Shared perception, pursuit, melee and recovery. The scene snapshot only
// lasts one physics step, so reacquire a cached target by its instance ID.
	const RoleTarget *flight_target(PhysicsDirectSpaceState3D *space, int i) {
		if (role_scene.empty()) return nullptr;
		if (routes[i].visible && role_scene[0].live) return &role_scene[0];
		const Vector3 at = points[i];
		const bool outside = at.z >= layout[10].z;
		const bool low = walkers[i].kind == K_KAMIKAZE && outside;
		const RoleTarget *support = nullptr, *mount = nullptr, *structure = nullptr, *block = nullptr;
		real_t drone_d = 25.f, mount_d = INFINITY, structure_d = INFINITY, block_d = INFINITY;
		for (const RoleTarget &t : role_scene) {
			if (!t.live || t.type == ROLE_PLAYER) continue;
			const real_t d = at.distance_squared_to(t.at);
			if (t.type == ROLE_ROBOT || t.type == ROLE_CREW) {
				if ((!outside || t.courier || t.type == ROLE_CREW) && d < drone_d) {
					drone_d = d;
					support = &t;
				}
			} else if (t.type == ROLE_GUN || t.type == ROLE_SITE || t.type == ROLE_POST) {
				if (d < mount_d) {
					mount_d = d;
					mount = &t;
				}
			} else {
				if (low && t.type == ROLE_WALL && t.blocking && d < block_d) {
					block_d = d;
					block = &t;
				}
				if (d < structure_d) {
					structure_d = d;
					structure = &t;
				}
			}
		}
		if (block) return block;
		if (support && reachable(space, hit_center(i), support->aim, *support)) return support;
		return mount ? mount : structure;
	}

	Vector3 flight_aim(int i, const RoleTarget &t) const {
		if (t.type == ROLE_PLAYER) return t.at + Vector3(0,.90f,0);
		if (t.type != ROLE_CORE && t.type != ROLE_WALL) return t.aim;
		const auto &s = air_specs[walkers[i].kind];
		const auto &b = role_types[walkers[i].kind];
		const Vector3 local = t.local(points[i]);
		if (t.type == ROLE_CORE)
			return t.global(Vector3(CLAMP(local.x, -1.85f, 1.85f), 1.7f, s.core_face + .12f));
		const bool outside = local.z >= s.wall_center;
		real_t face = outside ? b.face : b.face - b.wall_depth;
		if (t.box.gate) face = b.gate_depth * (local.z >= 0 ? .5f : -.5f);
		return t.global(Vector3(CLAMP(local.x, -1.72f, 1.72f), 1.86f, face + (outside ? .22f : -.22f)));
	}

	void recover_air(int i, Vector3 point) {
		Flight &f = flights[i];
		const Vector3 up(0,1,0), at = points[i];
		Vector3 away = flat(at - point).normalized();
		if (away.is_zero_approx()) away = Basis(up, walkers[i].yaw).get_column(2);
		const AirSpec &s = air_specs[walkers[i].kind];
		f.spent = false;
		f.recovery = at + away * 2.6f + away.cross(up) * (f.turn_side * 2.1f);
		f.recovery.y = MAX(at.y + 1.8f, point.y + s.height);
		f.turn_side = -f.turn_side;
		f.mode = RECOVER;
		f.left = s.recovery;
	}

#include "swarm_flight_needle.h"
#include "swarm_flight_kamikaze.h"
#include "swarm_flight_eggs.h"

	void flight_dive(PhysicsDirectSpaceState3D *space, int i, const RoleTarget &t, Vector3 point, double delta) {
		Walker &w = walkers[i];
		Flight &f = flights[i];
		const AirSpec &s = air_specs[w.kind];
		const Vector3 head = hit_center(i);
		if (w.kind == K_KAMIKAZE) {
			dive_kamikaze(space, i, t, point, delta);
			return;
		}
		if (f.left <= 0 || !reachable(space, head, point, t)) {
			recover_air(i, point);
			return;
		}
		if (head.distance_squared_to(point) > s.dive_reach * s.dive_reach) {
			fly_towards(space, i, point - Vector3(0,.23f,0), w.base_speed * 1.18f, delta);
			return;
		}

		w.velocity = Vector3();
		hover_turn(space, i, point - points[i], delta);
		w.contact = true;
		Route &r = routes[i];
		const Vector3 timing = layout[1], combat = layout[0];
		const double power = strike(r.target == t.id, r.delay, w.windup, role_power(i), w.tail_disabled ? combat.y : 1);
		if (power < 0) {
			r.target = t.id;
			w.windup = timing.x;
			r.delay = MAX(combat.z, timing.x + timing.y);
		} else if (power > 0) {
			r.target = 0;
			w.strike_left = timing.y;
			Vector3 contact = head - Basis(Vector3(0,1,0), w.yaw).get_column(2) * .67f;
			if (t.type == ROLE_WALL || t.type == ROLE_CORE) contact = t.closest(contact);
			role_event(i, "air_hit", head, contact, t.id, power, s.melee);
		}
		if (w.strike_left > 0) recover_air(i, point);
	}

	void fly_attack(PhysicsDirectSpaceState3D *space, int i, double delta) {
		Walker &w = walkers[i];
		Flight &f = flights[i];
		const Route &r = routes[i];
		const auto &s = air_specs[w.kind];
		if (!r.visible && r.search > 0) {
			f.victim = 0;
			f.mode = FLY;
			approach_air(space, i, r.last + Vector3(0,s.height,0), delta);
			return;
		}
		f.scan -= delta;
		const RoleTarget *victim = nullptr;
		if (r.visible && !role_scene.empty() && role_scene[0].live) victim = &role_scene[0];
		else {
			victim = role_target(f.base);
			if (f.scan <= 0 || !victim || victim->type == ROLE_PLAYER) {
				victim = flight_target(space, i);
				f.base = victim ? victim->id : 0;
				f.scan = .41;
			}
		}
		if (!victim) {
			w.velocity = Vector3();
			f.victim = 0;
			f.mode = FLY;
			return;
		}
		if (f.victim != victim->id) {
			f.victim = victim->id;
			f.bypass_until = 0;
			f.mode = FLY;
		}
		f.left = MAX(0., f.left - delta);
		const Vector3 point = flight_aim(i, *victim);
		w.destination = point;
		if (w.kind == K_FLYER && fly_needle(space, i, *victim, point, delta)) return;
		if (f.mode == RECOVER) {
			cruise_air(space, i, f.recovery, delta);
			if (f.left <= 0) f.mode = FLY;
			return;
		}
		const Vector3 head = hit_center(i), offset = point - head;
		const bool player = victim->type == ROLE_PLAYER;
		const bool occupied = !player && (f.mode != DIVE || offset.length_squared() > s.dive_reach * s.dive_reach)
				&& dive_obstructed(i, offset);
		// If another attacker cuts into a dive, keep the spent shot and
		// the same victim while approaching from a clear side.
		if (occupied && f.neighbors >= 3) f.mode = FLY;
		if (f.mode != DIVE) {
			if (occupied && f.neighbors >= 3) {
				// Rejoin the approach from the current side. Going straight
				// through to an arbitrary orbit angle would cut across the
				// occupied column before reaching free space.
				const Vector3 radial = flat(-offset).normalized();
				const Vector3 side = radial.cross(Vector3(0,1,0));
				const Vector3 orbit = radial * 5.4f + side * (air_spacing * f.turn_side);
				approach_air(space, i, point + orbit + Vector3(0,s.height + 1.9f,0), delta);
				return;
			}
			if (flat(offset).length_squared() > s.dive_range * s.dive_range || std::abs(offset.y) >= 7.f ||
					!reachable(space, head, point, *victim)) {
				approach_air(space, i, point + Vector3(0,s.height,0), delta);
				return;
			}
			if ((player && player_dives >= dive_limit) || occupied) {
				f.angle += real_t(delta * .76);
				const Vector3 orbit(Math::cos(f.angle) * 5.4f, s.height + 1.9f, Math::sin(f.angle) * 5.4f);
				cruise_air(space, i, point + orbit, delta);
				return;
			}
			f.bypass_until = 0;
			f.mode = DIVE;
			f.left = s.dive_time;
		}
		flight_dive(space, i, *victim, point, delta);
	}
