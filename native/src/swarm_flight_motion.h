// The same 3D grid serves both the HQ-14 drift field and the physical
// separation of nearby hulls. Only adjacent cells are visited. The field
// changes every six steps, while motion and contacts run at 60 Hz.
	struct FlightLink { int x, y, z, next; };
	std::vector<FlightLink> air_links;
	std::array<int,4096> air_heads{};
	std::vector<int> aircraft, nearby_air, site_users, approaching;
	int loaded_count = 0;
	std::vector<Sector> sky;
	Ref<PhysicsShapeQueryParameters3D> sky_query, air_hulls[KIND_COUNT], fallen_hulls[KIND_COUNT];

	void clear_air_queries() {
		air_links.clear();
		site_users.clear();
		air_shapes.clear();
		aircraft.clear();
		nearby_air.clear();
		sky.clear();
		sky_query.unref();
		for (auto &q : air_hulls) q.unref();
		for (auto &q : fallen_hulls) q.unref();
	}

	static uint32_t flight_bucket(int x, int y, int z) {
		return (uint32_t(x) * 73856093u ^ uint32_t(y) * 19349663u ^ uint32_t(z) * 83492791u) & 4095;
	}

	template<class F>
	void air_neighbors(int i, F test) const {
		const FlightLink &cell = air_links[i];
		for (int z = cell.z-1; z <= cell.z+1; ++z)
			for (int y = cell.y-1; y <= cell.y+1; ++y)
				for (int x = cell.x-1; x <= cell.x+1; ++x)
					for (int j = air_heads[flight_bucket(x,y,z)]; j >= 0; j = air_links[j].next) {
						const auto &other = air_links[j];
						if (j != i && other.x == x && other.y == y && other.z == z) test(j);
					}
	}

	bool player_dive(const Flight &f) const {
		return f.mode == DIVE && !role_scene.empty() && f.victim == role_scene[0].id;
	}

	void prepare_air_grid(bool sample = false) {
		player_dives = 0;
		aircraft.clear();
		air_links.resize(walkers.size());
		air_shapes.resize(walkers.size());
		site_users.assign(air_specs[K_TRANSPORTER].sites.size(), 0);
		loaded_count = 0;
		approaching.clear();
		air_heads.fill(-1);
		// 4.2 m covers two Thunderwing capsules plus one tick of closing.
		const real_t scale = 1.f / MAX(4.2f, air_spacing);
		for (int i = 0; i < ids.size(); ++i) {
			if (!ids[i] || !air_kind(walkers[i].kind)) continue;
			aircraft.push_back(i);
			Flight &f = flights[i];
			player_dives += player_dive(f);
			air_shapes[i] = flight_body(i, points[i]);
			loaded_count += air_shapes[i].loaded;
			if (f.site >= 0) ++site_users[f.site];
			if (f.grouped && f.drop_leg > 0) approaching.push_back(i);
			if (f.mode == LAUNCH) continue;
			const Vector3 cell = (points[i] * scale).floor();
			int &head = air_heads[flight_bucket(int(cell.x), int(cell.y), int(cell.z))];
			air_links[i] = {int(cell.x), int(cell.y), int(cell.z), head};
			head = i;
		}
		if (sample) return;
		approach_order();
		if (tick % 6) return;
		for (int i : aircraft) {
			Flight &f = flights[i];
			f.drift = Vector3();
			f.neighbors = f.bank = 0;
			if (f.mode == LAUNCH) continue;
			nearby_air.clear();
			air_neighbors(i, [&](int j) {
				if (j >= i) return;
				++flight_counts.neighbors;
				const real_t spacing = pair_spacing(i,j);
				if (points[i].distance_squared_to(points[j]) < spacing*spacing) nearby_air.push_back(j);
			});
			// Stable accumulation on ties, including coincident starts.
			std::sort(nearby_air.begin(), nearby_air.end());
			for (int j : nearby_air) {
				const Vector3 offset = points[j] - points[i];
				const real_t d = offset.length();
				const Vector3 away = d > .01f ? offset / d : Vector3(1,0,0);
				const Vector3 force = away * (2.7f * (1 - d / pair_spacing(i,j)));
				if (f.mode == FORMATION && flights[j].mode == FORMATION) {
					// When two crossing lanes converge, bank on opposite
					// sides vertically instead of fighting the scripted
					// lateral turn. The higher craft keeps the high side.
					const int above = offset.y > 0 ? 1 : -1;
					f.bank -= above;
					flights[j].bank += above;
				}
				++f.neighbors;
				++flights[j].neighbors;
				flights[j].drift += force;
				f.drift -= force;
			}
		}
	}

#include "swarm_flight_spacing.h"

	Ref<PhysicsShapeQueryParameters3D> flight_query(real_t radius, real_t height, int mask) {
		Ref<CapsuleShape3D> shape;
		shape.instantiate();
		shape->set_height(height);
		shape->set_radius(radius);
		Ref<PhysicsShapeQueryParameters3D> q;
		q.instantiate();
		q->set_shape(shape);
		q->set_collision_mask(mask);
		return q;
	}

	// Any point of a 4 x 2 x 4 cell lies within 3 m of its centre.
	// The longer of the two look-ahead rays is sqrt(5² + 2.2²) m.
	// Include the bomber socket offset. Positive results always fall back
	// to actual hulls and rays. No result survives a physics step.
	bool open_sky(PhysicsDirectSpaceState3D *space, int i) {
		if (sky_query.is_null()) {
			sky_query = flight_query(8.8f, 17.6f, 9);
			sky.resize(4096);
		}
		const Vector3 at = role_head(i);
		const int x = int(std::floor(at.x * .25f)), y = int(std::floor(at.y * .5f)), z = int(std::floor(at.z * .25f));
		Sector &sector = sky[flight_bucket(x,y,z)];
		if (sector.frame != tick || sector.x != x || sector.y != y || sector.z != z) {
			sky_query->set_transform(Transform3D(Basis(), Vector3(4*x + 2, 2*y + 1, 4*z + 2)));
			sector = {x, y, z, tick, space->intersect_shape(sky_query, 1).is_empty()};
		}
		return sector.clear;
	}

	struct AirContact {
		real_t fraction = 1;
		Vector3 normal;
		int64_t target = 0;
	};

	void prepare_air_hull(int i, Vector3 at) {
		auto &q = air_hulls[walkers[i].kind];
		const uint32_t mask = (air_kind(walkers[i].kind) || carried(i)) ? 9u : clearance->get_collision_mask();
		if (q.is_null()) {
			const auto shape = role_capsule(i);
			q = flight_query(shape.x, shape.y, mask);
		} else if (walkers[i].kind == K_RIPPER) {
			// A falling passenger uses ground support again. The same
			// species can also fly over access geometry in the same step.
			q->set_collision_mask(mask);
		}
		q->set_transform(body_pose(i, at));
		q->set_motion(Vector3());
	}

	bool air_clear(PhysicsDirectSpaceState3D *space, int i, Vector3 at) {
		prepare_air_hull(i, at);
		return space->intersect_shape(air_hulls[walkers[i].kind], 1).is_empty();
	}

	void cast_air_hull(PhysicsDirectSpaceState3D *space, int i, Vector3 at, Vector3 motion, AirContact &contact) {
		if (motion.is_zero_approx()) return;
		prepare_air_hull(i, at);
		sweep_air_shape(space, air_hulls[walkers[i].kind], motion, contact, true);
	}

	void sweep_air_shape(PhysicsDirectSpaceState3D *space, const Ref<PhysicsShapeQueryParameters3D> &q,
			Vector3 motion, AirContact &contact, bool identify) {
		const Transform3D start = q->get_transform();
		q->set_motion(motion);
		const auto sweep = space->cast_motion(q);
		++flight_counts.sweeps;
		q->set_motion(Vector3());
		if (sweep.size() < 2 || sweep[0] >= contact.fraction) return;
		contact.fraction = sweep[0];
		contact.normal = -motion.normalized();
		contact.target = 0;
		q->set_transform(Transform3D(start.basis, start.origin + motion * sweep[1] + motion.normalized() * SEAT_DEPTH));
		const Dictionary rest = space->get_rest_info(q);
		if (rest.is_empty()) return;
		contact.normal = rest["normal"];
		if (!identify) return;
		Object *collider = ObjectDB::get_instance(uint64_t(rest["collider_id"]));
		if (!collider || !collider->has_meta("target")) return;
		const Variant owner = collider->get_meta("target");
		Object *target = owner.get_type() == Variant::OBJECT ? owner.get_validated_object() : nullptr;
		if (target) contact.target = int64_t(target->get_instance_id());
	}

#include "swarm_flight_fall.h"

	int64_t flight_move(PhysicsDirectSpaceState3D *space, int i, Vector3 motion, double delta, bool *wall = nullptr) {
		Walker &w = walkers[i];
		const real_t old_yaw = w.yaw;
		face_role(i, flat(motion / real_t(delta)), delta);
		Vector3 at = points[i];
		const bool clear = motion.length_squared() < 1.f && open_sky(space, i);
		if (!clear && old_yaw != w.yaw && !air_clear(space, i, at)) w.yaw = old_yaw;
		motion = separate_hulls(i, motion, old_yaw);
		int64_t hit = 0;
		if (clear) at += motion;
		else {
			const int held = has_load(i) ? resolve(flights[i].passenger) : -1;
			for (int slide = 0; slide < 3 && !motion.is_zero_approx(); ++slide) {
				AirContact contact;
				cast_air_hull(space, i, at, motion, contact);
				if (held >= 0) cast_air_hull(space, held, passenger_position(i, at), motion, contact);
				at += motion * contact.fraction;
				if (contact.fraction >= 1) break;
				if (wall) *wall = true;
				if (!hit) hit = contact.target;
				motion = motion.slide(contact.normal) * (1 - contact.fraction);
			}
			// A shallow descent parallel to a sloping triangle may finish
			// inside it despite a clear sweep. Validate the carried seat
			// after yaw and all slides. Level out without gaining speed.
			if (held >= 0 && flights[i].mode != LAUNCH &&
					!air_clear(space, held, passenger_position(i, at))) {
				if (wall) *wall = true;
				const Vector3 level(at.x, points[i].y, at.z);
				if (level.y > at.y && air_clear(space, i, level) &&
						air_clear(space, held, passenger_position(i, level))) {
					at = level;
				} else {
					w.yaw = old_yaw;
					at = points[i];
				}
			}
		}
		if (!valid_flight_pose(i, at)) {
			w.yaw = old_yaw;
			at = points[i];
		}
		w.velocity = (at - points[i]) / real_t(delta);
		points[i] = at;
		air_shapes[i] = flight_body(i, at);
		return hit;
	}

	int64_t fly_towards(PhysicsDirectSpaceState3D *space, int i, Vector3 point, real_t rate, double delta) {
		Walker &w = walkers[i];
		const Flight &f = flights[i];
		w.destination = point;
		const Vector3 d = point - points[i];
		Vector3 desired = (flat(d) * 3.2f).limit_length(rate * f.wing_factor);
		desired.y = CLAMP(d.y * 3.6f, -air_specs[w.kind].descent, 7.f) * f.wing_factor;
		if (f.mode != LAUNCH) {
			const bool closing = f.mode == DIVE || f.bypass_until > f.clock || (f.mode == DELIVERY && f.drop_leg == 2 && d.length_squared() < air_spacing*air_spacing);
			desired += f.drift.limit_length(3.4f) * (closing ? .45f : 1.f);
		}
		const Vector3 velocity = w.velocity.move_toward(desired, real_t(delta * 33.));
		return flight_move(space, i, velocity * real_t(delta), delta);
	}

#include "swarm_flight_detour.h"

	void cruise_air(PhysicsDirectSpaceState3D *space, int i, Vector3 goal, double delta) {
		const bool detour = bypass_blockage(space, i, goal);
		const Vector3 at = points[i], forward = flat(goal - at).limit_length(5.f);
		if (!detour && !forward.is_zero_approx() && !open_sky(space, i)) {
			const Vector3 head = hit_center(i);
			Vector3 ahead = head + forward;
			// A passenger hangs below the ordinary clearance ray. On high
			// shelves a carrier can otherwise pin the seat to the rock.
			const int held = has_load(i) ? resolve(flights[i].passenger) : -1;
			AirContact low;
			if (held >= 0)
				cast_air_hull(space, held, passenger_position(i, at), forward.limit_length(4.f), low);
			if (low.fraction < 1 || first_obstacle(space, head, ahead, 9)) goal = at + Vector3(0,2.8f,0);
			else if (goal.y < at.y) {
				ahead.y = MAX(ahead.y - 2.2f, goal.y + .64f);
				if (held >= 0) {
					const Vector3 probe = forward.limit_length(4.f) + Vector3(0,ahead.y - head.y,0);
					cast_air_hull(space, held, passenger_position(i, at), probe, low);
				}
				if (low.fraction < 1 || first_obstacle(space, head, ahead, 9)) goal.y = at.y;
			}
		}
		fly_towards(space, i, goal, walkers[i].base_speed, delta);
	}

	void add_air_lane(int i, Vector3 &goal) const {
		const Flight &f = flights[i];
		if (f.lane != 0) goal.x += f.lane * Math::smoothstep(13.f, air_specs[walkers[i].kind].meeting_z, points[i].z - goal.z);
	}

	void approach_air(PhysicsDirectSpaceState3D *space, int i, Vector3 goal, double delta) {
		const auto &s = air_specs[walkers[i].kind];
		add_air_lane(i, goal);
		const real_t lead = 1.5f * std::abs(s.altitude - goal.y) * walkers[i].base_speed / s.descent;
		if (lead > .001f)
			goal.y = Math::lerp(goal.y, s.altitude, Math::smoothstep(s.dive_range, s.dive_range + lead, flat(goal - points[i]).length()));
		cruise_air(space, i, goal, delta);
	}

	void fly_launch(PhysicsDirectSpaceState3D *space, int i, double delta) {
		Flight &f = flights[i];
		f.launch_wait = MAX(0., f.launch_wait - delta);
		if (f.launch_wait > 0) return;
		const Walker &w = walkers[i];
		fly_towards(space, i, f.nest, w.base_speed * air_specs[w.kind].launch_rate, delta);
		if (points[i].y > f.nest.y - .32f) f.mode = FLY;
	}

	bool fly_formation(PhysicsDirectSpaceState3D *space, int i, double delta) {
		Flight &f = flights[i];
		if (!f.end) return false;
		const bool trial = f.end == f.path.size() - 1;
		if (f.wing_factor < 1 || (!trial && routes[i].visible && f.mode != LAUNCH)) {
			f.end = 0;
			if (f.mode == FORMATION) f.mode = FLY;
			return false;
		}
		const int from = f.ticks[f.leg-1], until = f.ticks[f.leg];
		++f.step;
		if (f.leg == 1) f.launch_wait = MAX(0., f.launch_wait - delta);
		else {
			const real_t ratio = real_t(f.step - from) / (until - from);
			Vector3 point = f.path[f.leg-1].lerp(f.path[f.leg], ratio);
			if (f.leg > 2) {
				const Vector2 drift = Vector2(f.drift.x, f.drift.z * .6f).limit_length(2.4f);
				const real_t remaining = real_t((f.ticks[f.end] - f.step) * delta);
				if (f.bank) {
					const real_t lift = MIN(1.6f, role_capsule(i).x + .55f);
					f.sidestep = f.sidestep.move_toward(Vector2(0, f.bank > 0 ? lift : -lift), real_t(delta * 2.4));
				} else {
					f.sidestep = f.sidestep.move_toward(Vector2(), real_t(delta * .67)) + drift * real_t(delta);
				}
				f.sidestep = f.sidestep.limit_length(MIN(1.6f, remaining * 2.4f));
				f.lag = Math::move_toward(f.lag, 0.f, real_t(delta * .67));
				point += Vector3(f.sidestep.x, f.sidestep.y, f.lag);
			}
			walkers[i].destination = f.path[f.leg];
			bool wall = false;
			flight_move(space, i, point - points[i], delta, &wall);
			const Vector3 offset = points[i] - point;
			if (offset.length_squared() > .0001f) {
				// Absorb an avoidance step within the existing bank envelope
				// and ease it back on the same clock. A real wall still
				// interrupts the route and hands control to local steering.
				const Vector3 shift = Vector3(f.sidestep.x, f.sidestep.y, f.lag) + offset;
				const real_t available = MIN(1.6f, real_t((f.ticks[f.end] - f.step) * delta * .67));
				if (wall || f.leg <= 2 || shift.length_squared() > available * available) {
					f.end = 0;
					if (f.mode == FORMATION) f.mode = FLY;
					return true;
				}
				f.sidestep = Vector2(shift.x, shift.y);
				f.lag = shift.z;
			}
		}
		if (f.step == until) {
			if (f.leg == 2) f.mode = FORMATION;
			if (f.leg == f.end) {
				f.gate_reached = trial;
				f.end = 0;
				f.mode = FLY;
			} else ++f.leg;
		}
		return true;
	}
