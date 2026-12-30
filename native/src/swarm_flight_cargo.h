// The carrier and its passenger always keep two independently damageable
// generation handles. A reservation alone changes neither pose nor priority.
	bool has_load(int i) const {
		if (!air_enabled || size_t(i) >= flights.size() || !flights[i].passenger) return false;
		const int j = resolve(flights[i].passenger);
		return j >= 0 && flights[j].held && flights[j].carrier == ids[i];
	}

	Vector3 passenger_position(int i, Vector3 at) const {
		return at - Vector3(0,1.43f,0) + Basis(Vector3(0,1,0), walkers[i].yaw).get_column(2) * .05f;
	}

	void seat_passenger(int i, int j) {
		Walker &w = walkers[j];
		points[j] = passenger_position(i, points[i]);
		w.yaw = walkers[i].yaw;
		w.velocity = walkers[i].velocity;
		w.up = Vector3(0,1,0);
		w.tilt = Vector2();
		w.moving = w.inside = false;
		w.airborne = true;
	}

	bool eligible_passenger(int j) const {
		if (!ids[j] || walkers[j].kind != K_RIPPER || ground_paused(j)) return false;
		const Stage stage = routes[j].stage;
		return (stage == INCOMING || stage == FRONT || stage == APPROACH) &&
				points[j].z > layout[10].z + 1.3f && points[j].z < 119.f;
	}

	void lift_passenger(int i, int j) {
		Flight &f = flights[i];
		Flight &p = flights[j];
		f.mode = DELIVERY;
		f.bypass_until = 0;
		f.victim = 0;
		f.left = 0;
		f.passenger = ids[j];
		p.carrier = ids[i];
		density_remove(j);
		p.held = true;
		Walker &w = walkers[j];
		w.rate = 1;
		w.windup = 0;
		if (size_t(j) < routes.size()) {
			routes[j].target = 0;
			routes[j].search = 0;
			routes[j].visible = false;
			routes[j].wall = -1;
		}
		seat_passenger(i, j);
		++air_revision;
		++flight_counts.pickups;
		spacing_dirty = true;
		indexed = false;
	}

	// Explicit start with a loaded seat (nest or a battle already in flight).
	// A pickup from a walking column goes through approach and contact below.
	bool embark(int64_t id, int64_t passenger) {
		const int i = resolve(id), j = resolve(passenger);
		if (!air_enabled || air_storm || i < 0 || j < 0 || walkers[i].kind != K_TRANSPORTER ||
				walkers[j].kind != K_RIPPER || ground_paused(j) || flights[j].carrier ||
				flights[i].passenger || flights[i].grip_lost || flights[i].mode != FLY) return false;
		flights[i].drop_leg = -1;
		lift_passenger(i, j);
		return true;
	}

	void release_passenger(int i, double stun, bool planned = false) {
		Flight &f = flights[i];
		const int j = resolve(f.passenger);
		f.passenger = 0;
		f.drop_leg = f.site = f.joined = -1;
		f.queue = 0;
		f.bypass_until = 0;
		if (f.mode == DELIVERY || f.mode == PICKUP) f.mode = FLY;
		if (j < 0 || flights[j].carrier != ids[i]) return;
		Flight &p = flights[j];
		p.carrier = 0;
		if (!p.held) return;
		p.held = false;
		p.dropping = true;
		p.stun = stun;
		walkers[j].velocity = stun > 1. ? flat(walkers[i].velocity).limit_length(3.1f) : Vector3();
		++air_revision;
		if (planned) ++flight_counts.deliveries;
		else ++flight_counts.falls;
	}

	void unlink_flight(int i, bool death) {
		Flight &f = flights[i];
		if (f.passenger) release_passenger(i, death ? UtilityFunctions::randf_range(1., 2.) : 1.2);
		if (!f.carrier) return;
		const int parent = resolve(f.carrier);
		if (parent >= 0 && flights[parent].passenger == ids[i]) {
			Flight &carrier = flights[parent];
			carrier.passenger = 0;
			carrier.drop_leg = carrier.site = carrier.joined = -1;
			carrier.queue = 0;
			if (carrier.mode == PICKUP || carrier.mode == DELIVERY) carrier.mode = FLY;
		}
		if (f.held) {
			++air_revision;
			// A passenger killed in the grip has no release momentum.
			// Only a living emergency release inherits the carrier's drift.
			if (death) {
				f.died_held = true;
				walkers[i].velocity = Vector3();
			}
		}
		f.held = false;
		f.carrier = 0;
	}

	void reserve_passenger(int i) {
		const real_t reach = air_specs[K_TRANSPORTER].pickup;
		real_t nearest = reach * reach;
		int selected = -1;
		for (int j = 0; j < ids.size(); ++j) {
			if (flights[j].carrier || !eligible_passenger(j)) continue;
			const real_t d = flat(points[i] - points[j]).length_squared();
			if (d < nearest) {
				nearest = d;
				selected = j;
			}
		}
		if (selected < 0) return;
		flights[selected].carrier = ids[i];
		Flight &f = flights[i];
		f.passenger = ids[selected];
		f.mode = PICKUP;
		f.bypass_until = 0;
		f.victim = 0;
	}

	bool clear_drop(PhysicsDirectSpaceState3D *space, Vector3 point) {
		const real_t above = air_specs[K_TRANSPORTER].drop_height + 1.9f;
		const Vector3 offsets[] = {{0,0,0},{-.72f,0,0},{.72f,0,0},{0,0,-.72f},{0,0,.72f}};
		sight->set_collision_mask(9);
		for (const Vector3 &offset : offsets) {
			sight->set_from(point + offset + Vector3(0,above,0));
			sight->set_to(point + offset - Vector3(0,.20f,0));
			const Dictionary hit = space->intersect_ray(sight);
			if (hit.is_empty() || std::abs(Vector3(hit["position"]).y - point.y) > .16f ||
					Vector3(hit["normal"]).y < .86f) return false;
		}
		return true;
	}

	// Allocate the inner lanes to the nearer sites and the outer lanes to
	// the rear pair. The coordinates come from the layout, not slot order.
	real_t passage_lane(int site) const {
		const auto &s = air_specs[K_TRANSPORTER];
		const Vector3 point = s.sites[site];
		real_t mean = 0;
		for (Vector3 p : s.sites) mean += p.x;
		mean /= s.sites.size();
		const real_t side = point.x < mean ? -1.f : 1.f;
		real_t lane = .5f;
		for (Vector3 p : s.sites)
			if ((p.x - mean) * side > 0 && p.z > point.z) lane += 1;
		return mean + side * lane * (air_spacing + role_types[K_TRANSPORTER].shape.x);
	}

	void approach_order() {
		if (approaching.empty()) return;
		std::sort(approaching.begin(), approaching.end(), [&](int a, int b) {
			const auto &f = flights[a], &g = flights[b];
			if (f.site != g.site) return f.site < g.site;
			if (f.drop_leg != g.drop_leg) return f.drop_leg > g.drop_leg;
			if (f.joined != g.joined) return f.joined < g.joined;
			return a < b;
		});
		int site = -1, rank = 0;
		for (int i : approaching) {
			auto &f = flights[i];
			if (site != f.site) {
				site = f.site;
				rank = 0;
			}
			f.queue = rank++;
		}
	}

	bool find_drop(PhysicsDirectSpaceState3D *space, int i, int waiting = -1) {
		const auto &s = air_specs[K_TRANSPORTER];
		if (s.sites.is_empty()) return false;
		const int first = UtilityFunctions::randi_range(0, s.sites.size()-1);
		// Choose among the authored sites only. Spread simultaneous
		// deliveries across clear columns, preserving randomized ties.
		int chosen = -1, fewest = INT32_MAX;
		real_t closest = INFINITY;
		for (int k = 0; k < s.sites.size(); ++k) {
			const int site = (first + k) % s.sites.size();
			if (waiting >= 0 && (flights[i].site == site || !density_clear(waiting, s.sites[site]))) continue;
			const real_t lane = std::abs(points[i].x - passage_lane(site));
			if (site_users[site] > fewest || (site_users[site] == fewest && lane >= closest) ||
					!clear_drop(space, s.sites[site])) continue;
			chosen = site;
			fewest = site_users[site];
			closest = lane;
			if (loaded_count <= 1) break;
		}
		if (chosen < 0) return false;
		Flight &f = flights[i];
		if (f.site >= 0) --site_users[f.site];
		f.site = chosen;
		++site_users[f.site];
		f.delivery[2] = s.sites[chosen] + Vector3(0,s.drop_height,0);
		if (f.grouped) f.delivery[1].x = passage_lane(chosen);
		return true;
	}

	bool chart_delivery(PhysicsDirectSpaceState3D *space, int i, bool from_nest) {
		if (!find_drop(space, i)) return false;
		Flight &f = flights[i];
		const AirSpec &s = air_specs[K_TRANSPORTER];
		f.delivery[0] = Vector3(s.passage.x, MAX(s.altitude, s.passage.y), from_nest ? 20.6f : MAX(points[i].z, 20.6f));
		f.delivery[1] = s.passage;
		// When several carriers approach at once, keep lateral order over
		// the parapet. Narrow the lanes towards the passage, then converge
		// on the selected courtyard column. A lone delivery is unchanged.
		f.grouped = loaded_count > int(from_nest);
		if (f.grouped) {
			f.delivery[1].x = passage_lane(f.site);
			f.delivery[0].x = f.delivery[1].x +
					CLAMP((points[i].x - f.delivery[1].x) * .5f, -2*air_spacing, 2*air_spacing);
		}
		f.drop_leg = 0;
		return true;
	}

	void deliver(PhysicsDirectSpaceState3D *space, int i, double delta) {
		Flight &f = flights[i];
		f.mode = DELIVERY;
		if (f.drop_leg < 0 && !chart_delivery(space, i, true)) {
			release_passenger(i, 1.2);
			return;
		}
		Vector3 goal = f.delivery[f.drop_leg];
		if (f.grouped && f.drop_leg == 1 && f.queue > 0) {
			// A release column has room for only one loaded body. Followers
			// progress through separated positions along the same approach.
			const auto &shape = role_types[K_TRANSPORTER].shape;
			goal.z += f.queue * (MAX(shape.y, air_spacing) + shape.x);
			goal.y = MIN(air_specs[K_TRANSPORTER].altitude, goal.y + f.queue * shape.x);
			cruise_air(space, i, goal, delta);
			return;
		}
		if (f.drop_leg == 1) approach_air(space, i, goal, delta);
		else cruise_air(space, i, goal, delta);
		const Vector3 d = goal - points[i];
		const bool reached = flat(d).length_squared() < .44f && std::abs(d.y) < .72f;
		if (f.drop_leg < 2) {
			// These are clearance waypoints. In a formation, cross their
			// plane anywhere in the lane above its minimum safe height.
			const real_t ahead = air_spacing * (f.drop_leg == 0 ? 2 : 1);
			if (!reached && !(f.grouped && d.z >= -ahead && std::abs(d.x) < air_spacing * 1.5f &&
					d.y < .72f && !first_obstacle(space, hit_center(i), f.delivery[f.drop_leg+1], 9))) return;
			if (f.drop_leg == 0) f.joined = tick;
			++f.drop_leg;
			return;
		}

		if (!reached) return;
		// Walls can be rebuilt after charting the route. Validate both the
		// authored column and the actual seat projection at release time.
		Vector3 site = goal - Vector3(0,air_specs[K_TRANSPORTER].drop_height,0);
		Vector3 seat = passenger_position(i, points[i]);
		seat.y = site.y;
		if (!clear_drop(space, site)) {
			if (!find_drop(space, i)) release_passenger(i, 1.2);
			return;
		}
		if (!clear_drop(space, seat)) return;
		const int j = resolve(f.passenger);
		// Occupancy uses the passenger's ground anchor, including opponents
		// that have just landed and are still stunned. Search another clear
		// column only when the centre is occupied as well.
		if (!density_clear(j, seat)) {
			if (!density_clear(j, site) && find_drop(space, i, j)) {
				f.drop_leg = 1;
				f.joined = tick;
			}
			return;
		}
		seat_passenger(i, j);
		release_passenger(i, .10, true);
	}

	// Crossing the pickup threshold does not guarantee room under the
	// grippers. Verify the actual passenger pose before committing both
	// handles, then expose its new capsule to later movers in this tick.
	bool free_grip(PhysicsDirectSpaceState3D *space, int i, int j) {
		const Vector3 seat = passenger_position(i, points[i]);
		if (!air_clear(space, j, seat)) return false;
		FlightBody loaded = air_shapes[i];
		loaded.loaded = true;
		loaded.cargo = body_axis(j, seat);
		bool clear = true;
		air_neighbors(i, [&](int other) {
			if (!clear || !ids[other]) return;
			Vector3 normal;
			clear = flight_gap(loaded, air_shapes[other], Vector3(), normal) >= 0;
		});
		return clear;
	}

	bool fly_transport(PhysicsDirectSpaceState3D *space, int i, double delta) {
		Flight &f = flights[i];
		if (has_load(i)) {
			deliver(space, i, delta);
			return true;
		}
		if (f.grip_lost) return false;
		int j = resolve(f.passenger);
		if (f.passenger && (j < 0 || flights[j].carrier != ids[i] || !eligible_passenger(j))) {
			release_passenger(i, 0);
			j = -1;
		}
		if (j < 0) {
			f.pickup_scan -= delta;
			if (f.pickup_scan > 0) return false;
			f.pickup_scan = .55;
			reserve_passenger(i);
			j = resolve(f.passenger);
			if (j < 0) return false;
		}
		const Vector3 goal = points[j] + Vector3(0,1.4f,0);
		const Vector3 d = goal - points[i];
		const bool clear = !first_obstacle(space, hit_center(i), goal, 9);
		if (clear && d.length_squared() < .90f) {
			if (!free_grip(space, i, j)) {
				fly_towards(space, i, goal + Vector3(0, .35f, 0), walkers[i].base_speed * .88f, delta);
			} else if (!chart_delivery(space, i, false)) {
				release_passenger(i, 0);
				f.pickup_scan = 1;
			} else {
				lift_passenger(i, j);
				air_shapes[i] = flight_body(i, points[i]);
				++loaded_count;
			}
		} else if (!clear || flat(d).length_squared() > 13.f) {
			approach_air(space, i, goal + Vector3(0,2.2f,0), delta);
		} else {
			fly_towards(space, i, goal + walkers[j].velocity * .15f, walkers[i].base_speed * .88f, delta);
		}
		return true;
	}

	void land_passenger(PhysicsDirectSpaceState3D *space, int i, double delta) {
		Flight &f = flights[i];
		Walker &w = walkers[i];
		Vector3 at = points[i];
		if (f.dropping) {
			w.velocity.y -= real_t(delta * 18.);
			Vector3 motion = w.velocity * real_t(delta);
			for (int slide = 0; slide < 3; ++slide) {
				AirContact contact;
				cast_air_hull(space, i, at, motion, contact);
				at += motion * contact.fraction;
				if (contact.fraction >= 1) break;
				if (contact.normal.y >= .707107f) {
					w.velocity = Vector3();
					w.up = contact.normal;
					// The column can fill during the drop or the carrier may
					// have died above the crowd. Recheck the live contact grid.
					if (!density_landing(space, i, at)) {
						at.y += SEAT_DEPTH;
						break;
					}
					f.dropping = false;
					w.airborne = false;
					density_place(i, at);
					spacing_dirty = true;
					break;
				}
				w.velocity = w.velocity.slide(contact.normal);
				motion = motion.slide(contact.normal) * (1 - contact.fraction);
			}
			points[i] = at;
			return;
		}
		f.stun = MAX(0., f.stun - delta);
		if (f.stun > 0) return;
		int wall = -1;
		Vector3 sand = at, up;
		if (!floor.march_floor(sand, up) || at.y > sand.y + .6f) {
			const int64_t target = first_obstacle(space, at + Vector3(0,.25f,0), at - Vector3(0,.28f,0), 1);
			const RoleTarget *support = role_target(target);
			if (support && support->type == ROLE_WALL) wall = support->index;
		}
		// Reset the old route, retaining perception acquired while falling
		// or stunned. The passenger resumes pursuit on its own sight clock.
		Route &r = routes[i];
		const double sight = r.sight, search = r.search, delay = r.delay;
		const Vector3 last = r.last;
		const bool visible = r.visible;
		route_resume(ids[i], at, wall);
		r.sight = sight;
		r.search = search;
		r.delay = delay;
		r.last = last;
		r.visible = visible;
	}
