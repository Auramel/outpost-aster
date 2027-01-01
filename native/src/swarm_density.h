// The steering grid predicts a preferred direction. This separate live index
// enforces contact for every ground role, including turns, shoves, emergence
// and passengers on the floor. Every accepted step updates its own link.
	struct Occupant {
		BodyAxis axis;
		real_t reach = 0, yaw = 0;
		int x = 0, z = 0, previous = -1, next = -1;
	};
	std::vector<Occupant> occupants;
	std::array<int, 16384> occupancy;
	real_t ground_reach = 0;

	static int density_cell(real_t coordinate) { return int(std::floor(coordinate * .5f)); }
	// Adjacent cells share cache lines. Check the full coordinates on
	// lookup, including on maps wider than the wrapped table.
	static int density_bucket(int x, int z) { return ((unsigned(z) & 127) << 7) | (unsigned(x) & 127); }

	void density_remove(int i) {
		if (size_t(i) >= occupants.size()) return;
		auto &b = occupants[i];
		if (!b.reach) return;
		if (b.previous < 0) occupancy[density_bucket(b.x,b.z)] = b.next;
		else occupants[b.previous].next = b.next;
		if (b.next >= 0) occupants[b.next].previous = b.previous;
		b.reach = 0;
	}

	void density_place(int i, Vector3 at) {
		density_place(i, body_axis(i, at));
	}

	void density_place(int i, const BodyAxis &a) {
		auto &b = occupants[i];
		const int x = density_cell(a.center.x), z = density_cell(a.center.z);
		if (!b.reach || b.x != x || b.z != z) {
			density_remove(i);
			int &head = occupancy[density_bucket(x,z)];
			if (head >= 0) occupants[head].previous = i;
			b.x = x;
			b.z = z;
			b.previous = -1;
			b.next = head;
			head = i;
		}
		b.axis = a;
		b.yaw = walkers[i].yaw;
		b.reach = a.radius + flat(a.half).length();
		ground_reach = MAX(ground_reach, b.reach);
	}

	template<class Check>
	bool density_near(int i, const BodyAxis &a, real_t pad, Check check) const {
		if (!ground_reach) return false;
		const int64_t *active = ids.ptr();
		const real_t extent = a.radius + flat(a.half).length() + pad;
		const real_t width = extent + ground_reach;
		const int x0 = density_cell(a.center.x - width), x1 = density_cell(a.center.x + width);
		const int z0 = density_cell(a.center.z - width), z1 = density_cell(a.center.z + width);
		for (int z = z0; z <= z1; ++z) {
			for (int x = x0; x <= x1; ++x) {
				for (int j = occupancy[density_bucket(x,z)]; j >= 0; j = occupants[j].next) {
					const auto &b = occupants[j];
					if (j == i || x != b.x || z != b.z || !active[j]) continue;
					const real_t range = extent + b.reach;
					if (flat(a.center - b.axis.center).length_squared() >= range * range) continue;
					if (check(j, b.axis)) return true;
				}
			}
		}
		return false;
	}

	static Vector3 density_gap(const BodyAxis &a, const BodyAxis &b) {
		// Upright ground axes are parallel to Y. This common pairing does
		// not need the full closest-segment solve for horizontal shells.
		if (!a.half.y || !b.half.y) return body_separation(a,b);
		Vector3 d = a.center - b.center;
		const real_t height = a.half.y + b.half.y;
		d.y -= CLAMP(d.y,-height,height);
		return d;
	}

	static bool density_overlap(const BodyAxis &a, const BodyAxis &b) {
		const real_t r = a.radius + b.radius;
		return density_gap(a,b).length_squared() < r * r;
	}

	bool density_clear(int i, Vector3 at) const {
		const BodyAxis a = body_axis(i, at);
		return !density_near(i, a, 0, [&](int, const BodyAxis &b) { return density_overlap(a,b); });
	}

	// Only initial placement and a falling passenger can arrive without
	// a previous free seat. Check the capsule and path against Jolt.
	bool density_landing(PhysicsDirectSpaceState3D *space, int i, Vector3 &at) {
		Walker &w = walkers[i];
		const Vector3 up = w.up, lift(0,.30f,0);
		if (density_clear(i, at)) return true;
		const real_t step = MAX(.32f, role_capsule(i).x * .60f);
		const auto &q = body_probe(i).hull;
		for (int ring = 1; ring <= 9; ++ring) {
			const int samples = MIN(8 * ring,32);
			for (int k = 0; k < samples; ++k) {
				const real_t angle = Math_TAU * ((k + i) % samples) / samples;
				const Vector3 delta = Vector3(Math::cos(angle), 0, Math::sin(angle)) * (ring * step);
				Vector3 point = at + delta;
				if (!density_clear(i, point)) continue;
				if (!seat_body(space, i, point, lift.y, .62f) || !density_clear(i, point)) continue;
				q->set_transform(body_pose(i, at + lift));
				q->set_motion(point - at);
				const auto sweep = space->cast_motion(q);
				q->set_motion(Vector3());
				if (sweep.size() < 2 || sweep[0] < 1) continue;
				at = point;
				return true;
			}
		}
		w.up = up;
		return false;
	}

	// The formation may be shifted twice, once by rock recovery and
	// once by an occupied seat. Inspect the final pose at the real
	// radius and yaw, with the terrain excluded from the blocker mask.
	bool free_formation(int i) const {
		if (!mixed) return true;
		// A tank also starts folded on an unsurveyed, single-goal
		// deployment. Only an entry path defines a real cave march.
		const auto &a = roles[i];
		return !a.confined && (a.path.size() == 1 || (!a.cave && a.path.is_empty()));
	}

	bool density_spawn_rock(PhysicsDirectSpaceState3D *space, int i, Vector3 at, bool exact = false) {
		if (mixed && !free_formation(i) && (roles[i].cave || roles[i].entry < roles[i].confined)) return false;
		// A two-sided triangle shell is hollow. The full capsule can
		// be inside the rock without touching a single triangle.
		const Vector4 shape = role_capsule(i);
		sight->set_from(at + Vector3(0,8.f,0));
		sight->set_to(at + Vector3(0,shape.z,0));
		sight->set_collision_mask(clearance->get_collision_mask());
		const Dictionary roof = space->intersect_ray(sight);
		if (!roof.is_empty()) {
			Object *body = roof["collider"];
			if (body && body->has_meta("assault_rock")) return true;
		}
		const bool standard = shape == STANDARD;
		if (standard && sector_clear(space,at + Vector3(0,STANDARD.z,0),Vector3(.1f,0,0))) return false;
		// The march box encloses a future step, including its vertical
		// sweep. A corner of that box can touch a rock even when the
		// existing capsule has a valid seat. Keep such a body in place.
		// Reserve the larger clearance only when finding a new seat.
		const auto &probe = exact ? body_probe(i).hull : (standard ? clearance : body_probe(i).sweep);
		probe->set_transform(body_pose(i,at));
		probe->set_motion(Vector3());
		if (exact) probe->set_exclude(clearance->get_exclude());
		const auto contacts = space->intersect_shape(probe,4);
		if (exact) probe->set_exclude(TypedArray<RID>());
		for (int k = 0; k < contacts.size(); ++k) {
			const Dictionary hit = contacts[k];
			Object *body = hit["collider"];
			if (body && body->has_meta("assault_rock")) return true;
		}
		return false;
	}

	// Reposition only a new, obstructed slot. Search for open sand
	// around the original seat before exposing a new contact. Never
	// relocate a living walker or a fighter already in a cave throat.
	bool density_spawn(PhysicsDirectSpaceState3D *space, int i, Vector3 &at) {
		const Vector3 origin = at;
		const bool seated = density_landing(space,i,at);
		// The basic marcher already has an assigned pose on the sand.
		// Keep it continuous. Role admissions still need room for the
		// first stride before a squad is exposed to the game.
		const bool rock = density_spawn_rock(space,i,at,!mixed && seated && at == origin);
		if (seated && !rock) return true;
		const Vector3 up = walkers[i].up;
		const real_t spacing = role_capsule(i).x;
		Vector3 back = flat(origin - goals[i]).normalized();
		if (back.is_zero_approx()) back = Vector3(0,0,1);
		auto available = [&](Vector3 point) {
			Vector3 normal;
			if (!floor.march_floor(point,normal) || normal.y < .707107f || !density_clear(i,point)) return false;
			if (density_spawn_rock(space,i,point)) return false;
			const real_t sand = point.y;
			if (!seat_body(space,i,point,3.4f,4.8f) || point.y < sand - .1f || !density_clear(i,point) ||
					density_spawn_rock(space,i,point)) return false;
			Vector3 bearing;
			if (!open_bearing(space,i,point,rock,bearing)) return false;
			if (!bearing.is_zero_approx()) {
				routes[i].slide.heading = bearing;
				routes[i].slide.distance = spacing + .75f;
			}
			at = point;
			return true;
		};
		// Prefer a flank of the obstructing rock to the pocket behind
		// it. Check the rear arc too before extending the formation.
		for (int rear = 0; rear <= int(rock); ++rear) {
			for (int ring = 1; ring <= 10; ++ring) {
				const int samples = 8 * ring;
				for (int j = 0; j < samples; ++j) {
					const real_t angle = Math_TAU * j / samples;
					const Vector3 shift = Vector3(Math::cos(angle),0,Math::sin(angle)) * (ring * spacing);
					if (rock && (shift.dot(back) > spacing) != bool(rear)) continue;
					if (available(origin + shift)) return true;
				}
			}
		}
		// Fill the next ranks behind this column if a whole local
		// ring is occupied. Stay in the same approach corridor.
		const Vector3 side(-back.z,0,back.x);
		for (int rank = 11; rank <= 64; ++rank) {
			const Vector3 rear = origin + back * (rank * spacing);
			for (int k = 0; k <= 16; ++k)
				if (available(rear + side * ((k % 2 ? (k+1)/2 : -k/2) * spacing))) return true;
		}
		walkers[i].up = up;
		return false;
	}

	// Look ahead while there is still space for a turn. A deployed
	// catapult and ranks moving against the column obstruct more traffic
	// than a file marching in the same direction. Re-evaluate the chosen
	// lane after another five metres, without routing cave files off-track.
	int flank_searches = 0;
	void density_flank(PhysicsDirectSpaceState3D *space, int i, Vector3 at, bool stopped = false) {
		Route &r = routes[i];
		if (!mixed || r.current < r.count || !free_formation(i) || role_capsule(i).w) return;
		const auto &t = role_types[walkers[i].kind];
		const real_t ahead = at.z - t.pass_z, span = t.pass_x - role_capsule(i).x;
		if (goals[i].z != t.pass_z || ahead < 15.f || ahead > 2.4f*t.pass_x ||
				std::abs(at.x) > span || flank_searches >= 24) return;
		++flank_searches;
		auto traffic = [&](Vector3 point) {
			int count = 0;
			const BodyAxis row{point,Vector3(),0};
			density_near(i,row,4.4f,[&](int j, const BodyAxis &b) {
				if (flat(b.center-point).length_squared() < 4.4f*4.4f) {
					const auto &other = walkers[j];
					count += other.kind == K_CATAPULT && roles[j].state != WALK ? 5 :
							other.velocity.z > -.4f ? 2 : 1;
				}
				return false;
			});
			return count;
		};
		const Vector3 row = at + Vector3(0,0,stopped ? -3.f : -10.f);
		const int load = traffic(row);
		if (!stopped && load < 27) return;
		const int out = at.x < 0 ? -1 : 1;
		int best = load - (stopped ? 0 : 4);
		Vector3 lane;
		for (int side : {out,-out}) {
			for (real_t reach : {6.f,12.f}) {
				Vector3 point = row;
				point.x = CLAMP(at.x + side*reach,-span,span);
				if (std::abs(point.x - at.x) < 2.f) continue;
				// Prefer the outside of one's own file. Avoid two ranks
				// trading places just because the next row is moving.
				const int cost = traffic(point) + (side == out ? 0 : 10) + (reach > 6.f ? 4 : 0);
				if (cost < best) { lane = point; best = cost; }
			}
		}
		if (lane.is_zero_approx()) return;
		const Vector3 heading = flat(lane - at).normalized();
		const Vector3 step = heading * (stopped ? 2.f : 7.f);
		if (!density_clear(i,at + heading*.16f) ||
				!lanes_clear(space,at,at+step,role_capsule(i).x+.10f)) return;
		r.flank = lane.x;
		walkers[i].next = tick;
		if (stopped) {
			r.slide.heading = heading;
			r.slide.distance = 1.8f;
		}
	}

	// An anchored battery can block the full width of a file. Start
	// the sidestep before the next rank removes the space to turn.
	// Use a short local heading on surveyed routes too, but never
	// replace a waypoint, cut across a bend or leave the cave throat.
	int passing_checks = 0;
	bool density_pass(PhysicsDirectSpaceState3D *space, int i, Vector3 at, Vector3 forward, bool stopped) {
		Route &r = routes[i];
		if (!mixed || r.current < r.count || r.slide.distance > 0 || passing_checks >= 12) return false;
		const Role &a = roles[i];
		const auto &t = role_types[walkers[i].kind];
		if (a.cave || a.entry < a.confined || (!stopped && at.z > t.pass_z + 2.4f*t.pass_x)) return false;
		const Vector4 body = role_capsule(i);
		const Vector3 side(-forward.z,0,forward.x);
		const BodyAxis row{at + forward * 3.f,Vector3(),0};
		int left = 0, right = 0, waiting = 0, guns = 0;
		real_t ahead = INFINITY, queue = INFINITY;
		density_near(i,row,4.8f,[&](int j, const BodyAxis &b) {
			const auto &other = walkers[j];
			const Vector3 gap = b.center - occupants[i].axis.center;
			const real_t along = gap.dot(forward), across = gap.dot(side);
			if (along < -.35f || along > 6.4f || std::abs(across) > 4.f) return false;
			const bool fixed = other.kind == K_CATAPULT && roles[j].state != WALK;
			if (fixed && flat(gap).length_squared() < 2.f*2.f) ++guns;
			const bool slow = flat(other.velocity).length_squared() < .25f;
			if (across < 0) left += fixed ? 5 : slow ? 2 : 1;
			else right += fixed ? 5 : slow ? 2 : 1;
			if (slow) ++waiting;
			if (along > 0 && std::abs(across) < body.x + occupants[j].reach + .25f) {
				if (fixed || (slow && (routes[j].slide.attempt || routes[j].current < routes[j].count)))
					ahead = MIN(ahead,along);
				if (slow) queue = MIN(queue,along);
			}
			return false;
		});
		// Avoid compressing a stationary group even when the rear
		// rank hides the actual obstruction farther down the file.
		if (stopped || waiting >= 4) ahead = MIN(ahead,queue);
		if (!std::isfinite(ahead) || (!stopped && ahead < .5f) || (stopped && waiting == 0)) return false;
		const bool surveyed = !free_formation(i);
		const Vector3 rim = density_edge(i,at);
		const int preferred = left != right ? (left < right ? -1 : 1) : (at.x < 0 ? -1 : 1);
		for (int sign : {preferred,-preferred}) {
			const real_t run = CLAMP(ahead - body.y*.5f - .8f,0.f,2.4f);
			Vector3 heading = (side * (2.f*sign) + forward*run).normalized();
			if (!density_clear(i,at + heading*.18f)) {
				if (!stopped) continue;
				heading = (side * sign - forward*.5f).normalized();
				if (!density_clear(i,at + heading*.18f)) {
					// Between two deployed shells neither tangent
					// may be free. Back out before taking the turn.
					if (guns < 2) continue;
					heading = (side * (.35f*sign) - forward).normalized();
					if (!density_clear(i,at + heading*.18f)) continue;
				}
			}
			// A fully boxed-in file must not consume the world-query
			// allowance before a following rank can still turn.
			if (heading.dot(rim) > .25f) continue;
			if (passing_checks >= 12) return false;
			++passing_checks;
			const real_t distance = surveyed ? 1.65f : 2.4f;
			Vector3 corner = at + heading * distance, up;
			if (!floor.march_floor(corner,up) || up.y < .8f ||
					!lanes_clear(space,at,corner,body.x+.08f)) continue;
			if (surveyed && (!density_grade(nullptr,at,corner) ||
					!lanes_clear(space,corner,corner+flat(goals[i]-corner).limit_length(2.f),body.x+.08f))) continue;
			r.slide.heading = heading;
			r.slide.distance = distance;
			r.slide.attempt = 0;
			walkers[i].next = tick;
			return true;
		}
		return false;
	}

	// A formation deployed immediately behind a rock has no upstream
	// bend from which to fan out. Choose a clear shoulder before the
	// second rank closes the turn. Preserve surveyed cave approaches.
	void density_departure(PhysicsDirectSpaceState3D *space, int i, Vector3 at, bool moving = false) {
		Route &r = routes[i];
		if (r.stage != INCOMING || !free_formation(i)) return;
		// A rear rank may reach this turn several seconds later.
		// Probe again only after another five metres of progress.
		r.next_look = at.z - 5.f;
		const Vector3 goal = moving ? density_approach(i,at) : goals[i];
		const Vector3 path = flat(goal - at);
		if (path.length_squared() < 12.f * 12.f) { r.next_look = 0; return; }
		const Vector3 forward = path.normalized(), side(-forward.z,0,forward.x);
		broad->set_transform(Transform3D(Basis(),at + forward * 3.5f + Vector3(0,.6f,0)));
		const auto hits = space->intersect_shape(broad,4);
		bool rock = false;
		for (int k = 0; k < hits.size(); ++k) {
			const Dictionary hit = hits[k];
			Object *body = hit["collider"];
			if (body && body->has_meta("assault_rock")) { rock = true; break; }
		}
		const real_t width = (mixed && roles[i].cave ? role_types[walkers[i].kind].shape.x : role_capsule(i).x) +
				(moving ? .28f : .10f);
		// Sand alone can block the start of an uphill approach. Use
		// indexed slope samples before paying for the clearance rays.
		for (int k = 1; !rock && k <= 4; ++k) {
			Vector3 sample = at + forward * (.5f * k), normal;
			if (floor.march_floor(sample,normal) && normal.y < .74f && normal.dot(forward) < -.08f) rock = true;
		}
		if (!rock && moving) density_flank(space,i,at);
		if (!rock) return;
		// The formation can turn towards a notch before the ordinary
		// five-metre survey. Verify the shoulder again near an outcrop.
		r.next_look = at.z - 2.f;
		if (lanes_clear(space,at,at + forward * 7.f,width)) return;
		// Give another flank a chance if a direct turn would cut
		// through a neighbour. Compare both sides at equal distance.
		real_t cost = INFINITY;
		for (real_t reach : {2.4f,4.2f,6.6f,9.f,12.f}) {
			if (reach >= cost) break;
			for (int sign : {1,-1}) {
				const Vector3 across = side * sign;
				real_t occupied = moving && !density_clear(i,at + across * .36f) ? 3.f : 0.f;
				// A clear first step can still put a whole file into
				// the same notch. Compare traffic at the turn itself.
				if (moving) {
					const BodyAxis bend{at + across*reach,Vector3(),0};
					density_near(i,bend,1.8f,[&](int, const BodyAxis &) {
						occupied += .40f;
						return reach + occupied >= cost;
					});
				}
				if (reach + occupied >= cost) continue;
				Vector3 corner = at + across * reach, up;
				if (!floor.march_floor(corner,up) || !lanes_clear(space,at,corner,width)) continue;
				Vector3 beyond = corner + forward * 10.f;
				if (!floor.march_floor(beyond,up) || !lanes_clear(space,corner,beyond,width)) continue;
				r.detour_goal = goal;
				r.current = 0;
				r.count = 2;
				r.detour[0] = corner;
				r.detour[1] = beyond;
				r.slide.distance = 0;
				cost = reach + occupied;
			}
		}
	}

	void density_start(PhysicsDirectSpaceState3D *space, Vector3 *live) {
		occupancy.fill(-1);
		occupants.resize(walkers.size());
		ground_reach = 0;
		bool births = false;
		const int count = int(walkers.size());
		const int64_t *active = ids.ptr();
		for (int i = 0; i < count; ++i) {
			occupants[i].reach = 0;
			if (!active[i] || walkers[i].buried || off_ground(i)) continue;
			if (routes[i].new_seat) births = true;
			else density_place(i,live[i]);
		}
		if (!births) return;
		// Seat longer hulls first. Reinforcements never displace a living
		// neighbour. Use occupancy at the actual seat after rock recovery.
		for (int pass = 0; pass <= 1; ++pass) {
			for (int i = 0; i < count; ++i) {
				Route &r = routes[i];
				if (!r.new_seat || !active[i] || (role_capsule(i).w == 0) != bool(pass)) continue;
				if (off_ground(i) || walkers[i].buried) { r.new_seat = false; continue; }
				r.new_seat = !density_spawn(space,i,live[i]);
				if (!r.new_seat) density_departure(space,i,live[i]);
				if (plans[i].goal != live[i]) spacing_dirty = true;
				plans[i].goal = live[i];
				density_place(i,live[i]);
			}
		}
	}

	// Reserve the wider shell before leaving a throat. If either the rock
	// lip or a neighbour blocks the change, try again on the next step.
	void density_unfold(PhysicsDirectSpaceState3D *space, int i, Vector3 &at) {
		if (roles[i].cave || occupants[i].axis.radius == role_capsule(i).x) return;
		const Vector3 up = walkers[i].up;
		Vector3 end = at;
		if (density_clear(i, at) && seat_body(space,i,end,.5f,1.f) && density_clear(i,end)) {
			at = end;
			density_place(i,end);
		} else {
			roles[i].cave = true;
			walkers[i].up = up;
		}
	}

	// Build one short list for the current mover. It stays valid until the
	// commit, as support and the several slide candidates run synchronously.
	std::vector<int> ground_nearby;
	void density_query(int i) {
		ground_nearby.clear();
		density_near(i, occupants[i].axis, .48f, [&](int j, const BodyAxis &) {
			ground_nearby.push_back(j);
			return false;
		});
	}

	bool local_clear(const BodyAxis &a) const {
		for (int j : ground_nearby)
			if (density_overlap(a, occupants[j].axis)) return false;
		return true;
	}

	// Remove only the inward displacement. At a head-on meeting pick
	// a passing side, then respect the other contact planes as well.
	// World support is evaluated on the adjusted displacement, never on
	// a point subsequently pushed sideways by the contact solver.
	Vector3 density_motion(int i, Vector3 at, Vector3 motion, bool sidestep = false) {
		if (ground_nearby.empty() || motion.is_zero_approx()) return motion;
		Walker &w = walkers[i];
		const auto &old = occupants[i];
		BodyAxis a = old.axis;
		if (w.yaw != old.yaw && role_capsule(i).w) {
			const auto turn = body_axis(i,at);
			if (local_clear(turn)) a = turn;
			else w.yaw = old.yaw;
		}
		const Vector3 intended = motion;
		// Usually no contact plane is active. Only need another
		// projected endpoint when the previous plane changed motion.
		auto projected = [&]() {
			BodyAxis candidate = a;
			candidate.center += motion;
			if (w.up.y > .7f) candidate.center.y -= motion.dot(w.up) / w.up.y;
			return candidate;
		};
		for (int pass = 0; pass < 3; ++pass) {
			bool changed = false;
			BodyAxis candidate = projected();
			for (int j : ground_nearby) {
				const BodyAxis &b = occupants[j].axis;
				const Vector3 d = density_gap(candidate,b);
				const real_t radius = a.radius + b.radius;
				if (d.length_squared() >= radius*radius) continue;
				const real_t lateral = flat(d).length();
				Vector3 normal = lateral > .00001f ? flat(d)/lateral : flat(a.center - b.center).normalized();
				if (normal.is_zero_approx()) normal = Vector3(i < j ? 1 : -1, 0, 0);
				const real_t reach = std::sqrt(MAX(0.f, radius*radius - d.y*d.y));
				motion += normal * (reach - lateral + .001f);
				const real_t speed = intended.length();
				if (!pass && sidestep && motion.length_squared() < .16f * speed * speed) {
					Vector3 tangent(-normal.z,0,normal.x);
					if (intended.dot(tangent) < -.02f * speed) tangent = -tangent;
					if (ground_nearby.size() > 1) {
						BodyAxis probe = a;
						probe.center += tangent * .24f;
						if (!local_clear(probe)) {
							probe.center -= tangent * .48f;
							if (local_clear(probe)) tangent = -tangent;
						}
					}
					motion += tangent * (speed * .56f);
					sidestep = false;
				}
				changed = true;
				candidate = projected();
			}
			if (!changed) break;
			motion = motion.limit_length(intended.length());
		}
		return motion;
	}

	// A height correction or a fallback step can invalidate an initially
	// clear plane. Recheck the supported 3D pose before updating the index.
	void density_commit(PhysicsDirectSpaceState3D *space, int i, Vector3 at, Vector3 &end, Vector3 old_up) {
		Walker &w = walkers[i];
		const auto &old = occupants[i];
		const bool turn = w.yaw != old.yaw && role_capsule(i).w;
		if (!turn && end == at) return;
		const Vector3 travel = flat(end - at);
		BodyAxis a = body_axis(i,end);
		const bool changed = flat(a.center - old.axis.center).length_squared() > .48f * .48f;
		bool clear = changed ? density_clear(i,end) : local_clear(a);
		// Two opposing rock faces can form a pit narrower than one
		// stride. A legal downhill slide into it has no legal reverse
		// step. Keep the last safe support before entering that notch.
		const bool longitudinal = role_capsule(i).w != 0;
		if (clear && !travel.is_zero_approx() && longitudinal) {
			// A long hull rotates as it walks. A five-step projection
			// with fixed yaw can reject the only turn out of a bank.
			const Vector3 heading = travel.normalized();
			if (w.up.y < .707107f && !sector_clear(space,end + Vector3(0,STANDARD.z,0),Vector3())) {
				clear = pocket_descent(space,i,end,heading,travel.length());
			} else if (routes[i].stage <= FRONT && end.y < at.y - .002f && w.up.y < .98f) {
				Vector3 sand = end, normal;
				if (floor.march_floor(sand,normal) && end.y > sand.y + .035f && end.y < sand.y + STEP_DOWN &&
						!sector_clear(space,end + Vector3(0,STANDARD.z,0),Vector3()))
					clear = pocket_lane(space,i,end,heading,1) || pocket_lane(space,i,end,-heading,1) ||
							open_origin(space,i,end);
			}
		} else if (clear && !travel.is_zero_approx()) {
			const Route &r = routes[i];
			// A contact can deflect the final motion farther out than
			// the preferred heading. Stay on the high side of a surveyed
			// leg until an actual bypass has been selected.
			if (mixed && r.stage == INCOMING && r.current >= r.count && r.slide.distance <= 0 &&
					w.up.y < .84f && end.y < at.y - .01f && travel.dot(density_edge(i,at)) > .005f)
				clear = false;
			const bool approach = r.stage == INCOMING || (r.stage == FRONT && at.z > 55.f);
			if (clear && (w.up.y < .707107f || (approach && end.y < at.y + .002f)) &&
					!sector_clear(space,end + Vector3(0,STANDARD.z,0),travel)) {
				const Vector3 heading = travel.normalized();
				const real_t stride = travel.length();
				if (w.up.y < .707107f) clear = pocket_descent(space,i,end,heading,stride);
				if (clear && approach) {
					// The sector query excludes the sand. Do not impose
					// the outcrop test on gates or moving barricades.
					clearance->set_transform(Transform3D(Basis(),end + Vector3(0,STANDARD.z,0)));
					const auto hits = space->intersect_shape(clearance,1);
					if (!hits.is_empty()) {
						const Dictionary hit = hits[0];
						Object *body = hit["collider"];
						if (body && body->has_meta("assault_rock"))
							clear = pocket_open(space,i,end,heading,stride);
					}
				}
			}
		}
		if (clear && turn && travel.is_zero_approx()) {
			clear = body_step(space,i,at,end,nullptr);
			a = body_axis(i,end);
			if (clear) clear = local_clear(a);
		}
		if (!clear) {
			// A candidate rejected after seating did not start a
			// successful slide. Retry before the next gait window.
			Pocket &slide = routes[i].slide;
			if (slide.distance > 0 && (longitudinal ? w.up.y < .707107f : !travel.is_zero_approx())) {
				slide.distance = 0;
				slide.retry = tick + 3;
			}
			w.up = old_up;
			w.yaw = old.yaw;
			w.next = tick;
			end = at;
			return;
		}
		density_place(i,a);
	}

	// On the outer shoulder of a surveyed leg, a lateral avoidance
	// impulse can carry an entire file over a one-way drop. Inspect the
	// sand beside that file and favour the inside only at a steep edge.
	Vector3 density_edge(int i, Vector3 at) {
		if (!mixed || routes[i].stage != INCOMING) return Vector3();
		const auto &a = roles[i];
		if (a.entry <= 0 || a.entry < a.confined || a.entry >= a.path.size()) return Vector3();
		const Vector3 axis = flat(goals[i] - a.path[a.entry-1]);
		const real_t length = axis.length();
		if (length < 3.f) return Vector3();
		const Vector3 along = axis / length, side(-along.z,0,along.x);
		const real_t error = (at - goals[i]).dot(side);
		const real_t radius = role_capsule(i).x;
		if (std::abs(error) < radius + .46f) return Vector3();
		const Vector3 outward = error < 0 ? -side : side;
		Vector3 rim = at + outward * (radius + .82f) + along * .72f, normal;
		if (!floor.march_floor(rim,normal) || normal.y < .8f || std::abs(rim.y - at.y) > .84f) return outward;
		return Vector3();
	}

	// A clear chest ray can pass above a slope too steep for the feet.
	// Use a short sampling interval on the indexed sand. On the final
	// candidate, also test each segment against live world geometry.
	bool density_grade(PhysicsDirectSpaceState3D *space, Vector3 from, Vector3 to) {
		const Vector3 delta = flat(to-from), lift(0,.64f,0);
		const int steps = MAX(1,int(std::ceil(delta.length() * 2.f)));
		const Vector3 step = delta / steps;
		for (int k = 0; k < steps; ++k) {
			Vector3 point = from + step, normal;
			if (!floor.march_floor(point,normal) || normal.y < .707107f) return false;
			if (space && !clear_line(space,from + lift,point + lift,clearance->get_collision_mask())) return false;
			from = point;
		}
		return true;
	}

	// Follow the low side of a bank to a walkable saddle. A route
	// missed on the uphill side may require more lateral travel than
	// the ordinary rock bypass. Search one stalled route per tick.
	bool density_saddle(PhysicsDirectSpaceState3D *space, int i, Vector3 at, Vector3 goal, Vector3 &corner) {
		const Vector3 forward = flat(goal-at).normalized(), side(-forward.z,0,forward.x);
		real_t best = 42.f;
		int tests = 0;
		for (int k = 0; k < 36; ++k) {
			const real_t angle = (k % 2 ? (k+1)/2 : -k/2) * Math_PI / 18;
			const Vector3 heading = forward * Math::cos(angle) + side * Math::sin(angle);
			if (!density_clear(i,at + heading * .18f)) continue;
			Vector3 test = at, normal;
			for (int j = 1; j <= 34; ++j) {
				test += heading * .5f;
				if (!floor.march_floor(test,normal) || normal.y < .707107f) break;
				if (j < 4 || (j % 2)) continue;
				const real_t length = j * .5f + flat(goal-test).length();
				if (length >= best || !density_grade(nullptr,test,goal)) continue;
				if (++tests > 5) return best < 42.f;
				if (!pocket_lane(space,i,at,heading,3) || !density_grade(space,at,test) ||
						!density_grade(space,test,goal)) continue;
				best = length;
				corner = test;
				break;
			}
		}
		return best < 42.f;
	}

	// Moving back and forth along a cliff can look like progress to the
	// short contact solver. If an open-field waypoint has not got nearer
	// in two seconds, reconnect to the outgoing leg on foot. Only search
	// one local neighbourhood per tick, never all actors or all routes.
	int rejoin_tick = -1;
	bool density_rejoin(PhysicsDirectSpaceState3D *space, int i, Vector3 at, real_t distance_squared) {
		Route &r = routes[i];
		Pocket &s = r.slide;
		const auto &a = roles[i];
		if ((s.watch > tick && s.waypoint == a.entry) || walkers[i].leg_factor <= 0) return false;
		const real_t distance = std::sqrt(distance_squared);
		const bool stalled = s.waypoint == a.entry && distance >= s.remaining - 1.f;
		if (stalled && rejoin_tick == tick) {
			s.watch = tick + 1 + i % 11;
			return false;
		}
		s.remaining = stalled ? MIN(s.remaining,distance) : distance;
		s.waypoint = a.entry;
		s.watch = tick + 120 + i % 11;
		if (!stalled) return false;
		// A temporary queue on a supported approach is not a missing
		// route. A lateral detour to the following waypoint could put
		// the column on the wrong side of a newly opened narrow gate.
		const Vector3 approach = flat(goals[i] - at);
		if (!density_clear(i,at + approach.limit_length(.30f)) &&
				(s.contact > tick || (walkers[i].up.y > .97f &&
				lanes_clear(space,at,at+approach.limit_length(4.f),role_capsule(i).x)))) return false;
		const Vector3 ahead = a.path[a.entry+1];
		rejoin_tick = tick;
		const real_t width = role_capsule(i).x + .11f;
		const Vector3 up(0,MAX(.62f,width*.78f),0);
		const bool bank = walkers[i].up.y < .94f && flat(ahead-at).length_squared() <= 28.f*28.f;
		if (bank && !density_grade(nullptr,at,ahead)) {
			Vector3 corner;
			if (density_saddle(space,i,at,ahead,corner)) {
				r.detour[0] = corner;
				r.current = 0;
				r.count = 1;
				r.detour_goal = ahead;
				r.stuck = 0;
				s.distance = 0;
				s.traveled = 0;
				s.contact = 0;
				// Allow time to gain lateral clearance before comparing
				// remaining distance to the next pin again.
				s.waypoint = a.entry + 1;
				s.remaining = flat(ahead-at).length();
				s.watch = tick + 300;
				walkers[i].next = tick;
				return true;
			}
		}
		auto connect = [&](Vector3 goal, bool retreat) {
			const Vector3 out = flat(goal-at);
			if (out.length_squared() > 28.f*28.f || (!retreat && out.z > 1.f)) return false;
			const Vector3 direction = out.normalized(), side(-direction.z,0,direction.x);
			Vector3 corner;
			const bool direct = density_clear(i,at + direction * .22f) &&
					lanes_clear(space,at,goal,width) && pocket_lane(space,i,at,direction,3);
			if (!direct) {
				bool found = false;
				for (real_t reach : {2.4f + width, 5.5f + width, 9.f + width}) {
					for (int k : {0, 1, -1, 2, -2, 3, -3, 4, -4, 5, -5, 6}) {
						const real_t angle = k * Math_PI / 6;
						const Vector3 heading = direction * Math::cos(angle) + side * Math::sin(angle);
						Vector3 normal;
						corner = at + heading * reach;
						if (!floor.march_floor(corner,normal) || std::abs(corner.y-at.y) > reach * .82f ||
								(bank && !density_grade(nullptr,at,corner)) ||
								!density_clear(i,at + heading * .18f) ||
								!clear_line(space,at+up,corner+up,clearance->get_collision_mask()) ||
								!lanes_clear(space,corner,goal,width) || !pocket_lane(space,i,at,heading,3)) continue;
						found = true;
						break;
					}
					if (found) break;
				}
				if (!found) return false;
			}
			r.count = r.current = 0;
			r.detour_goal = retreat ? goals[i] : goal;
			if (!direct) r.detour[r.count++] = corner;
			if (retreat) r.detour[r.count++] = goal;
			s.distance = 0;
			s.contact = 0;
			s.attempt = 0;
			s.traveled = 0;
			walkers[i].next = tick;
			return true;
		};
		if (connect(ahead,false)) return true;
		// If neither forward connection works, walk back around the
		// previous bend. Do not advance the entry index on this leg.
		if (a.entry > a.confined && flat(a.path[a.entry-1]-at).length_squared() > 4.f) {
			// A distant next waypoint may be beyond the local rejoin
			// horizon. That alone does not invalidate this leg. Once
			// the barrier opens, stop routing the queue backwards.
			if ((walkers[i].up.y > .97f && lanes_clear(space,at,at+approach.limit_length(12.f),width)) ||
					(bank && density_grade(space,at,at+approach.limit_length(8.f)))) return false;
			// A corner buried in a file should not reverse into that
			// same file. Only retreat from a free shoulder of the route.
			if (density_clear(i,at + flat(goals[i]-at).limit_length(.18f)))
				connect(a.path[a.entry-1],true);
		}
		return false;
	}

	// The surveyed cave bends need a precise turn. In the open each
	// waypoint is a cross section of the route. Two shells can pass the
	// same pin side by side, without having to touch its exact center.
	bool density_arrived(PhysicsDirectSpaceState3D *space, int i, Vector3 at) {
		const Vector3 delta = flat(at - goals[i]);
		if (delta.length_squared() < entry_tolerance(i)) return true;
		if (!mixed) return false;
		const auto &a = roles[i];
		if (a.entry < a.confined) return false;
		const real_t reach = MAX(1.05f, role_capsule(i).x + .66f);
		if (a.entry + 1 < a.path.size()) {
			// A centre already within one body width may turn in place.
			// A horizontal ray here can hit the dune itself uphill.
			if (delta.length_squared() <= reach*reach) return true;
			const Vector3 forward = flat(a.path[a.entry+1] - goals[i]).normalized();
			const real_t past = delta.dot(forward);
			const real_t width = reach + 2.4f;
			if (past < -reach || delta.length_squared() - past*past > width*width)
				return density_rejoin(space,i,at,delta.length_squared());
			// A centre ray can miss a ledge at the rim of a foot.
			// Only round a wide bend if the outgoing leg admits the
			// whole shell. Each actual step still needs full support.
			const Vector3 out = flat(a.path[a.entry+1] - at).limit_length(2.f);
			if (lanes_clear(space,at,at+out,role_capsule(i).x + .04f)) return true;
			return density_rejoin(space,i,at,delta.length_squared());
		}
		const auto &t = role_types[walkers[i].kind];
		if (t.pass_x > 0 && goals[i].z == t.pass_z) {
			if (std::abs(at.x) > t.pass_x) return false;
			if (at.z <= t.pass_z + .5f) return true;
			// Projecting wings can put the flank line behind both the
			// strike position and the assembly line. Form up outside the
			// actual parapet instead of pushing through the first rank.
			return at.z <= t.pass_z + layout[3].x + 1.f &&
					at.z <= perimeter_at(at.x) + layout[3].x + .35f;
		}
		if (a.entry <= 0 || a.entry >= a.path.size()) return false;
		const Vector3 along = flat(goals[i] - a.path[a.entry-1]).normalized();
		const real_t past = delta.dot(along), width = reach + 2.4f;
		return past >= -reach && delta.length_squared() - past*past <= width*width;
	}

	// Do not steer a successful sidestep back into the same occupied
	// column. On the final straight, retain it within the assigned lane
	// and still respect the flanking limits on the way to the front.
	Vector3 density_approach(int i, Vector3 at) const {
		Vector3 goal = goals[i];
		if (!mixed || roles[i].entry + 1 < roles[i].path.size() || roles[i].entry < roles[i].confined)
			return goal;
		const auto &t = role_types[walkers[i].kind];
		if (t.pass_x > 0 && goal.z == t.pass_z && std::abs(goal.x) <= t.pass_x) {
			const real_t lane = CLAMP(at.x,goal.x-2.4f,goal.x+2.4f);
			goal.x = routes[i].flank ? routes[i].flank : CLAMP(lane,-t.pass_x,t.pass_x);
		}
		return goal;
	}

	bool detour_arrived(PhysicsDirectSpaceState3D *space, const Route &r, Vector3 at, Vector3 goal, real_t radius) {
		const real_t d = flat(r.detour[r.current]-at).length_squared();
		if (d < .20f) return true;
		const real_t reach = radius + .5f;
		if (r.stage != INCOMING || d > reach*reach) return false;
		const Vector3 next = r.current+1 < r.count ? r.detour[r.current+1] : goal;
		return lanes_clear(space,at,at+flat(next-at).limit_length(1.5f),radius);
	}

	// Leave a retaining shelf in the fighter's own file. If the
	// intervening bays have been removed, use the short supported
	// traverse. Otherwise clear the entire outline before turning.
	Vector3 transit_point(PhysicsDirectSpaceState3D *space, int i, Vector3 at, real_t lane) {
		Route &r = routes[i];
		const Vector3 gate = sections[outer_gate].at;
		const real_t width = role_capsule(i).x + .08f;
		lane = CLAMP(lane,-.78f,.78f);
		if (std::abs(at.x) <= 1.13f && at.z >= gate.z + 1.f) r.waypoint = 3;
		if (!r.waypoint) {
			r.exit = at;
			const Vector3 across(lane,at.y,at.z);
			if (at.z >= gate.z + 3.5f && lanes_clear(space,at,across,width)) r.waypoint = 2;
			else {
				for (int k = 0; k < outline.size(); ++k)
					r.exit.z = MAX(r.exit.z,outline[k].z + width + 1.f);
				r.exit.z += (i % 4) * 1.12f;
				r.waypoint = 1;
			}
		}
		if (r.waypoint == 1) {
			if (at.z < r.exit.z - .35f) return Vector3(at.x,at.y,r.exit.z);
			r.waypoint = 2;
		}
		if (r.waypoint == 2) {
			const real_t distance = std::abs(at.x);
			// Turn gradually into the mouth without converging all
			// ranks onto a single centre point outside the entrance.
			const real_t z = distance > 3.2f ? at.z : MIN(at.z,gate.z + 2.45f + distance);
			return Vector3(lane,at.y,z);
		}
		return gate + Vector3(lane,0,2.15f);
	}

	// Sample a short queue at each outer face, at most once per
	// quarter second. Use the same live spatial hash as body contacts.
	int density_queue(int wall) {
		Section &s = sections[wall];
		if (s.sample > tick) return s.waiting;
		s.sample = tick + 15;
		s.waiting = 0;
		const BodyAxis row{s.at + s.out * 3.2f, Vector3(), 0};
		density_near(-1,row,5.6f,[&](int j, const BodyAxis &) {
			const auto &r = routes[j];
			if ((r.stage == FRONT || r.stage == APPROACH) && r.wall == wall && !r.past) ++s.waiting;
			return false;
		});
		return s.waiting;
	}

	// A full outer face can be approached from another unoccupied
	// section. Keep the authored cost, breach priority and tank gate
	// exclusion. Do not redirect fighters already attacking a section.
	int density_front(int i, Vector3 at, int preferred) {
		Route &r = routes[i];
		const Section &face = sections[preferred];
		if (r.past || !face.outer || r.target || at.z > face.at.z + 19.f || at.z < face.at.z + 1.f)
			return preferred;
		if (r.redirect > tick && r.wall >= 0 && sections[r.wall].outer &&
				(!sections[r.wall].blocking || face.blocking)) return r.wall;
		const int waiting = density_queue(preferred);
		if (waiting < 14) return preferred;
		auto price = [&](int j, int queued) {
			return std::abs(at.x - sections[j].at.x) + costs[j].y + MAX(0,queued-10) * .68f;
		};
		int best = preferred;
		real_t cost = price(preferred,waiting);
		for (int j = 0; j < int(sections.size()); ++j) {
			const Section &other = sections[j];
			if (!other.outer || j == preferred || (other.blocking && !face.blocking) ||
					(tanks[i] && other.gate && !other.blocking && !gallery_breached()) || std::abs(at.x-other.at.x) > 18.f) continue;
			const real_t next = price(j,density_queue(j));
			if (next + 1.f < cost) { best = j; cost = next; }
		}
		if (best != preferred) r.redirect = tick + 135 + i % 30;
		return best;
	}

	// An arch of touching shells can lock both files at the ramp.
	// Yield only to a stalled inner file or to a touching shoulder
	// already yielding to it. Propagate strictly outwards so the
	// two neighbours cannot keep asking one another to step aside.
	void density_yield(int i, Vector3 at, Vector3 &goal) {
		Route &r = routes[i];
		const BodyAxis &a = occupants[i].axis;
		if (tick >= r.yield_until) {
			for (int j : ground_nearby) {
				const Route &other = routes[j];
				const BodyAxis &b = occupants[j].axis;
				const bool jam = other.wall == inner_gate && other.stage == CROSS && other.blocked >= .35 &&
						std::abs(b.center.x) <= .82f && std::abs(b.center.z - a.center.z) <= .6f;
				const bool shoulder = other.yield_until > tick && b.center.x * a.center.x > 0 &&
						std::abs(b.center.x) + .25f < std::abs(a.center.x);
				if (!jam && !shoulder) continue;
				const real_t contact = a.radius + b.radius + (shoulder ? .12f : .025f);
				if (density_gap(a,b).length_squared() > contact*contact) continue;
				r.yield_until = tick + 6;
				break;
			}
		}
		if (tick < r.yield_until) goal = at + Vector3(at.x < 0 ? -.35f : .35f,0,.03f);
	}

	// Keep the assigned destination while it is free. If another body
	// occupies it, approach the same section at a clear lateral offset.
	// Keep the exact standoff, wall priorities and limits of the gate.
	Vector3 density_frontage(PhysicsDirectSpaceState3D *space, int i, const Section &s, Vector3 at, Vector3 point) {
		const Vector3 tangent(s.out.z,0,-s.out.x);
		// The inner ramp narrows behind the jambs. Take the two
		// supported lanes before reaching the foot of the incline.
		real_t span = s.gate && !s.outer && !s.blocking ? .70f : 1.13f;
		if (s.gate) {
			if (tanks[i]) {
				// Full-size shells need the axis of the gallery and a
				// straight run before the first part of the arch.
				point.x = s.at.x;
				return point;
			}
			if (!s.blocking) {
				// Guide both files onto the ramp before they meet the
				// inner jambs. Do not send an outer file across its peer
				// to recover the original formation offset.
				const real_t channel = MIN(.70f,role_capsule(i).x + .06f);
				point.x = at.x < 0 ? -channel : channel;
				if (std::abs(at.x) <= .15f) point.x = at.x;
				return point;
			}
			point.x = CLAMP(point.x,-span,span);
		}
		Route &r = routes[i];
		const int wall = r.wall;
		const real_t offset = (point - s.at).dot(tangent);
		const bool row = s.outer && !s.gate && s.blocking && r.stage == APPROACH &&
				size_t(wall+1) < role_boxes.size() && size_t(wall+2) < role_scene.size();
		if (row && r.lane_wall == wall) {
			const Vector3 assigned = point + tangent * (r.lane - offset);
			if (tick < r.lane_check || r.target || flat(at-assigned).length_squared() <= .04f) return assigned;
		}
		r.lane_wall = -1;
		if (flat(point - at).length_squared() <= .04f) return point;
		Vector3 foot = point;
		foot.y = at.y;
		if (density_clear(i,foot)) return point;
		const real_t radius = role_capsule(i).x;
		if (!s.gate && size_t(wall+1) < role_boxes.size()) {
			const auto &box = role_boxes[wall+1];
			span = CLAMP(MIN(box.hi.x,-box.lo.x) - radius, span, row ? 4.8f : 2.15f);
		}
		const real_t lane = CLAMP((at - s.at).dot(tangent), -span, span);
		if (row) {
			// The formation offsets fit only the first two attackers.
			// Probe the same wall at the same standoff, in order of lateral
			// distance. Keep that lane through windup and across cooldowns.
			const auto &target = role_scene[wall+2];
			r.lane_wall = wall;
			r.lane_check = tick + 21 + i % 9;
			r.lane = CLAMP(lane,-2.15f,2.15f);
			const int sign = lane < 0 ? -1 : 1;
			const real_t width = radius * 2.f + .055f;
			for (int k = 0; k * width <= 2.f * span; ++k) {
				for (int side : {sign,-sign}) {
					if (!k && side != sign) continue;
					const real_t x = lane + side * k * width;
					if (std::abs(x) > span) continue;
					const Vector3 seat = foot + tangent * (x - offset);
					if (!density_clear(i,seat)) continue;
					const Vector3 eye = seat + Vector3(0,walkers[i].aim_y,0);
					const real_t depth = (seat - s.at).dot(s.out);
					if (first_obstacle(space,eye,eye - s.out * (depth + .68f),1) != target.id) continue;
					r.lane = x;
					return point + tangent * (x - offset);
				}
			}
			return point + tangent * (r.lane - offset);
		}
		return point + tangent * (lane - offset);
	}
