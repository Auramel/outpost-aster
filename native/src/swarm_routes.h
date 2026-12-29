// Included in AsterSwarmMarch. World queries stay on the physics thread.
	static void bind_routes() {
		bind_roles();
		ClassDB::bind_method(D_METHOD("_rock_changed"), &AsterSwarmMarch::rock_changed);
		ClassDB::bind_method(D_METHOD("route_clear", "pose", "extents", "center", "outward", "plane", "hulls"), &AsterSwarmMarch::route_clear);
		ClassDB::bind_method(D_METHOD("route_setup", "layout", "walls", "perimeter"), &AsterSwarmMarch::route_setup);
		ClassDB::bind_method(D_METHOD("route_step", "delta", "state", "targets", "robots"), &AsterSwarmMarch::route_step);
		ClassDB::bind_method(D_METHOD("route_resume", "id", "position", "wall"), &AsterSwarmMarch::route_resume);
		ClassDB::bind_method(D_METHOD("route_info", "slot"), &AsterSwarmMarch::route_info);
	}

	enum Stage { INCOMING, FRONT, APPROACH, CROSS, INSIDE, TRANSIT, RAMP, LEDGE, DROP };
	struct Pocket {
		Vector3 anchor, heading, retreat;
		real_t traveled = 0, distance = 0;
		int check = 0, retry = 0, attempt = 0;
	};
	struct Route {
		int64_t generation = 0, target = 0, gun = 0;
		Stage stage = INCOMING;
		int wall = -1, breach = -1, waypoint = 0;
		bool past = false, visible = false;
		double update = 0, delay = 0, sight = 0, search = 0, blocked = 0;
		Vector3 last, exit, detour_goal, refused, from;
		int rock = -1;
		Vector3 detour[3];
		int current = 0, count = 0;
		double stuck = 0;
		Pocket slide;
	};
	struct Section {
		Vector3 at, out;
		bool gate, outer;
		real_t height;
		bool blocking = false, vulnerable = false;
	};
	std::vector<Route> routes;
	std::vector<Section> sections;
	int outer_gate = -1, inner_gate = -1;
	PackedVector3Array layout, costs, outline;
	Ref<PhysicsRayQueryParameters3D> sight;
	Ref<PhysicsShapeQueryParameters3D> capsule, broad, corridor;
	struct Sector {
		int x = 0, y = 0, z = 0, frame = -1;
		bool clear = false;
	};
	std::vector<Sector> sectors;

	// A repeated vertical cast at a rock can reject the exact same
	// motion for many frames. Remember only that failure, never an
	// accepted step or a ray. Always recheck other bodies on the sweep.
	struct Rock {
		uint64_t id;
		Transform3D pose, local;
		RID body, shape;
		uint32_t layer;
		Ref<PhysicsShapeQueryParameters3D> others;
		int checked = -1;
		bool valid = true;
	};
	std::vector<Rock> rocks;
	Ref<CapsuleShape3D> rock_sweep;
	static constexpr real_t STEP_LIFT = .14f, STEP_DOWN = .36f, SEAT_DEPTH = .003f;

#include "swarm_roles.h"
#include "swarm_pockets.h"
	std::vector<Order> plans;

	void rock_changed() {
		for (Rock &rock : rocks) rock.valid = false;
	}

	int register_rock(const Dictionary &hit) {
		const uint64_t id = hit["collider_id"];
		for (int i = 0; i < int(rocks.size()); ++i)
			if (rocks[i].id == id) return rocks[i].valid ? i : -1;
		auto *body = Object::cast_to<PhysicsBody3D>(ObjectDB::get_instance(id));
		if (!body || body->get_class() != String("StaticBody3D") || !body->has_meta("assault_rock")) return -1;
		auto owners = body->get_shape_owners();
		if (owners.size() != 1 || body->shape_owner_get_shape_count(owners[0]) != 1) return -1;
		const auto shape = body->shape_owner_get_shape(owners[0], 0);
		if (shape.is_null() || !shape->is_class("ConcavePolygonShape3D")) return -1;
		const Callable changed(this, "_rock_changed");
		if (!shape->is_connected("changed", changed) && shape->connect("changed", changed) != OK) return -1;
		Ref<PhysicsShapeQueryParameters3D> others;
		others.instantiate();
		others->set_shape(rock_sweep);
		others->set_collision_mask(clearance->get_collision_mask());
		TypedArray<RID> skip = clearance->get_exclude().duplicate();
		skip.push_back(body->get_rid());
		others->set_exclude(skip);
		rocks.push_back({id, body->get_global_transform(), body->shape_owner_get_transform(owners[0]),
				body->get_rid(), shape->get_rid(), body->get_collision_layer(), others});
		return int(rocks.size()) - 1;
	}

	bool isolated(PhysicsDirectSpaceState3D *space, int index, Vector3 end) {
		Rock &rock = rocks[index];
		if (!rock.valid) return false;
		if (rock.checked != tick) {
			auto *body = Object::cast_to<PhysicsBody3D>(ObjectDB::get_instance(rock.id));
			rock.valid = false;
			if (!body || !body->is_inside_tree() || !body->can_process() || body->get_world_3d() != world ||
					body->get_collision_layer() != rock.layer || body->get_rid() != rock.body ||
					body->get_global_transform() != rock.pose) return false;
			const auto owners = body->get_shape_owners();
			if (owners.size() != 1 || body->is_shape_owner_disabled(owners[0]) || body->shape_owner_get_shape_count(owners[0]) != 1 ||
					body->shape_owner_get_transform(owners[0]) != rock.local) return false;
			const auto shape = body->shape_owner_get_shape(owners[0], 0);
			if (shape.is_null() || shape->get_rid() != rock.shape) return false;
			rock.checked = tick;
			rock.valid = true;
		}
		rock.others->set_transform(Transform3D(Basis(), end + Vector3(0, STANDARD.z + STEP_LIFT - STEP_DOWN * .5f, 0)));
		return space->intersect_shape(rock.others, 1).is_empty();
	}

	void route_setup(const PackedVector3Array &data, int count, const PackedVector3Array &perimeter) {
		routes.clear();
		rocks.clear();
		// Lengthen the capsule axis by the full stroke, plus room at
		// both ends for the final contact probe. Inflate the radius
		// independently, without shortening the axis.
		const real_t margin = .005f;
		rock_sweep.instantiate();
		rock_sweep->set_height(STANDARD.y + STEP_DOWN + 2 * (SEAT_DEPTH + margin));
		rock_sweep->set_radius(STANDARD.x + margin);
		sections.clear();
		inner_gate = outer_gate = -1;
		if (count < 2 || perimeter.is_empty() || data.size() != int64_t(11 + walkers.size()) + 3LL * count || clearance.is_null()) return;
		layout = data;
		outline = perimeter;
		for (int i = 0; i < count; ++i) {
			const Vector3 flags = data[13 + 3*i];
			sections.push_back({data[11 + 3*i], data[12 + 3*i], flags.x != 0, flags.y != 0, flags.z});
			if (flags.x) (flags.y ? outer_gate : inner_gate) = i;
		}
		if (outer_gate < 0 || inner_gate < 0) return;
		routes.resize(walkers.size());
		costs.resize(count);
		sight.instantiate();
		capsule.instantiate();
		Ref<CapsuleShape3D> shape;
		shape.instantiate();
		shape->set_height(STANDARD.y);
		shape->set_radius(STANDARD.x);
		capsule->set_shape(shape);
		capsule->set_collision_mask(clearance->get_collision_mask());
		// The upright axis extends by .075 vertically at either end.
		// Inflate its radius by half a standard horizontal step so that
		// ramps, wall faces and moving props anywhere in the sweep count.
		corridor.instantiate();
		Ref<CapsuleShape3D> envelope;
		envelope.instantiate();
		envelope->set_height(STANDARD.y + .15f + .09f);
		envelope->set_radius(STANDARD.x + .045f);
		corridor->set_shape(envelope);
		corridor->set_collision_mask(clearance->get_collision_mask());
		corridor->set_exclude(clearance->get_exclude());
		sectors.assign(2048, Sector{});
		broad.instantiate();
		Ref<CapsuleShape3D> sphere;
		sphere.instantiate();
		sphere->set_height(8.4f);
		sphere->set_radius(4.2f);
		broad->set_shape(sphere);
		broad->set_collision_mask(clearance->get_collision_mask());
		broad->set_exclude(clearance->get_exclude());
	}

	// Distance between the current capsule axis and a convex repair piece.
	// Each support plane gives a lower bound. Keep the opening clear only
	// when separation has been proved, including at the sloping buttresses.
	static bool overlaps_hull(const BodyAxis &axis, const PackedVector3Array &hull) {
		const Vector3 center = axis.center;
		Vector3 d = hull[0] - center;
		for (int step = 0; step < 48; ++step) {
			if (d.length_squared() <= axis.radius * axis.radius) return true;
			Vector3 p = hull[0];
			for (int j = 1; j < hull.size(); ++j)
				if (d.dot(hull[j]) < d.dot(p)) p = hull[j];
			p -= center;
			p += d.dot(axis.half) > 0 ? -axis.half : axis.half;
			if (d.dot(p) > axis.radius * d.length()) return false;
			const Vector3 edge = p - d;
			if (edge.length_squared() < 1e-10f) break;
			d += edge * CLAMP(-d.dot(edge) / edge.length_squared(), 0.f, 1.f);
		}
		return true;
	}

	bool route_clear(Transform3D pose, Vector3 extents, double center, Vector3 outward, double plane,
			const TypedArray<PackedVector3Array> &hulls) const {
		const Transform3D local = pose.affine_inverse();
		for (int i = 0; i < points.size(); ++i) {
			if (walkers[i].detailed || walkers[i].buried) continue;
			const Vector3 p = local.xform(points[i]);
			if (std::abs(p.x) < extents.x && p.y < extents.y && p.y > -1.2f && std::abs(p.z - center) < extents.z &&
					(hulls.is_empty() || outward.dot(points[i] - pose.origin) < plane)) return false;
			if (hulls.is_empty() && role_capsule(i) != STANDARD) {
				const BodyAxis axis = body_axis(i, points[i]);
				const Vector3 reach = local.basis.xform(axis.half).abs() + Vector3(1,1,1) * axis.radius;
				const Vector3 offset = local.xform(axis.center);
				if (std::abs(offset.x) < extents.x - STANDARD.x + reach.x &&
						std::abs(offset.z - center) < extents.z - STANDARD.x + reach.z &&
						offset.y - reach.y < extents.y && offset.y + reach.y > 0) return false;
			}
		}
		for (int j = 0; j < hulls.size(); ++j) {
			const PackedVector3Array hull = hulls[j];
			if (hull.is_empty()) continue;
			AABB bounds(hull[0], Vector3());
			for (int k = 1; k < hull.size(); ++k) bounds.expand_to(hull[k]);
			for (int i = 0; i < points.size(); ++i) {
				if (walkers[i].detailed || walkers[i].buried) continue;
				const BodyAxis axis = body_axis(i, points[i]);
				if (bounds.grow(role_capsule(i).y * .5f).has_point(axis.center) && overlaps_hull(axis, hull)) return false;
			}
		}
		return true;
	}

	real_t perimeter_at(real_t x) const {
		for (int i = 1; i < outline.size(); ++i) {
			const Vector3 a = outline[i - 1], b = outline[i];
			if (x <= b.x && b.x > a.x) return a.lerp(b, CLAMP((x - a.x) / (b.x - a.x), 0.f, 1.f)).z;
		}
		return outline[outline.size()-1].z;
	}

	// Resume after a landing. A wall is supplied only for a ledge contact.
	bool route_resume(int64_t id, Vector3 at, int wall) {
		const int i = resolve(id);
		if (i < 0 || size_t(i) >= routes.size() || !at.is_finite() || wall < -1 || wall >= int(sections.size())) return false;
		Route &r = routes[i];
		r = Route{};
		r.generation = id;
		r.wall = wall;
		r.stage = at.z >= layout[10].z || at.y < layout[4].y - .5f ? FRONT : INSIDE;
		r.past = r.stage == INSIDE || at.z < perimeter_at(at.x) - .6f;
		if (wall >= 0) r.stage = LEDGE;
		Walker &w = walkers[i];
		w.inside = r.stage == INSIDE;
		w.windup = w.strike_left = 0;
		if (mixed) {
			Role &a = roles[i];
			a.entry = a.path.size();
			a.cave = false;
			if (w.kind != K_REAPER && w.kind != K_STAR && w.kind != K_STORM) {
				a.state = WALK;
				a.left = 0;
				a.quills = 0;
				a.victim = 0;
				w.action = a.enraged ? RAGE : NORMAL;
				w.action_phase = 0;
				if (w.buried) a.spent = true;
				w.buried = false;
				spacing_dirty = true;
			}
		}
		w.velocity = Vector3();
		w.next = tick;
		w.airborne = false;
		w.up = Vector3(0, 1, 0);
		points[i] = at;
		if (w.kind == K_STORM) index_veils();
		indexed = false;
		return true;
	}

	void return_to_gate(Route &r, Vector3 at, bool heavy) const {
		if (heavy) {
			r.past = false;
			r.breach = -1;
			r.stage = FRONT;
			r.update = 0;
			return;
		}
		r.exit = at;
		if (r.breach >= 0 && !sections[r.breach].blocking)
			r.exit = sections[r.breach].at + sections[r.breach].out * 2.45f;
		else r.exit.z = MAX(at.z, perimeter_at(at.x) + 2.5f);
		r.waypoint = 0;
		r.stage = TRANSIT;
	}

	Vector3 around_warehouse(Vector3 at, Vector3 to) const {
		const Vector3 center = layout[7], half = layout[8];
		const AABB box(center - half, 2 * half);
		if (at.z <= box.position.z || !box.intersects_segment(at, to)) return to;
		const real_t lane = center.x + (at.x < center.x ? -1 : 1) * (half.x + .27f);
		const real_t z = std::abs(at.x - center.x) < half.x ? box.get_end().z + .26f : box.position.z - .34f;
		return Vector3(lane, at.y, z);
	}

	Vector3 ramp_point(const Section &s, real_t depth) const {
		const real_t t = CLAMP((layout[10].x - depth) / (layout[10].x - layout[10].y), 0.f, 1.f);
		return s.at - s.out * depth + Vector3(0, t * s.height, 0);
	}

	Vector3 route_info(int i) const {
		if (i < 0 || size_t(i) >= routes.size() || walkers[i].detailed) return Vector3(-1, 0, 0);
		return Vector3(routes[i].stage, walkers[i].windup, walkers[i].strike_left);
	}

	static Vector3 flat(Vector3 p) { return Vector3(p.x, 0, p.z); }

	bool clear_line(PhysicsDirectSpaceState3D *space, Vector3 from, Vector3 to, int mask = 9) {
		sight->set_from(from);
		sight->set_to(to);
		sight->set_collision_mask(mask);
		return space->intersect_ray(sight).is_empty();
	}

	// Probe the three lanes of the authored rock bypass. Use the same
	// indexed sand as the march, then check live blockers on each lane.
	bool lanes_clear(PhysicsDirectSpaceState3D *space, Vector3 start, Vector3 end, real_t half_width) {
		const Vector3 d = flat(end - start), forward = d.normalized();
		const Vector3 width = forward.cross(Vector3(0, 1, 0)) * half_width;
		const Vector3 lift(0, .57f, 0);
		const int count = MAX(1, int(std::ceil(d.length())));
		Vector3 last = start, normal;
		for (int k = 1; k <= count; ++k) {
			Vector3 p = start + d * (real_t(k) / count);
			if (!floor.march_floor(p, normal) || (normal.y < .74f && normal.dot(forward) < -.08f)) return false;
			for (int j = -1; j <= 1; ++j) {
				const Vector3 lane = lift + width * j;
				if (!clear_line(space, last + lane, p + lane, clearance->get_collision_mask())) return false;
			}
			last = p;
		}
		return true;
	}

	void bypass(PhysicsDirectSpaceState3D *space, Route &r, Vector3 at, Vector3 goal, Vector3 normal, real_t half_width) {
		const Vector3 forward = flat(goal - at).normalized(), vertical(0, 1, 0);
		if (normal.dot(forward) >= -.12f) normal = -forward;
		Vector3 tangent = normal.cross(vertical);
		if (tangent.dot(forward) < 0) tangent = -tangent;
		r.detour_goal = goal;
		r.current = r.count = 0;
		for (int attempt = 0; attempt < 3; ++attempt) {
			Vector3 start = at, up;
			if (attempt) {
				start += (attempt == 1 ? -forward : normal) * 2.08f;
				if (!floor.march_floor(start, up) || !clear_line(space, at + vertical * .57f, start + vertical * .57f, clearance->get_collision_mask())) continue;
				tangent = forward.cross(vertical);
			}
			for (real_t distance : {3.6f, 6.8f, 11.f}) {
				for (int side : {1, -1}) {
					Vector3 corner = start + tangent * (distance * side);
					if (!attempt) corner += normal * 1.15f;
					if (!floor.march_floor(corner, up) || !lanes_clear(space, start, corner, half_width)) continue;
					const Vector3 beyond = corner + forward * (distance + (attempt ? 2.3f : 1.9f));
					if (!lanes_clear(space, corner, beyond, half_width)) continue;
					if (attempt) r.detour[r.count++] = start;
					r.detour[r.count++] = corner;
					r.detour[r.count++] = beyond;
					return;
				}
			}
		}
	}

	// One negative query covers every standard sweep centred in this
	// 4 x 2 x 4 sector. The box corner is at most (2.67,1.79,2.67)
	// from its centre. Never reuse this result across physics steps.
	bool sector_clear(PhysicsDirectSpaceState3D *space, Vector3 center, Vector3 motion) {
		const int x = int(std::floor(center.x * .25f)), y = int(std::floor(center.y * .5f)), z = int(std::floor(center.z * .25f));
		const uint32_t key = uint32_t(x) * 73856093u ^ uint32_t(y) * 19349663u ^ uint32_t(z) * 83492791u;
		Sector &sector = sectors[key & (sectors.size() - 1)];
		if (sector.frame != tick || sector.x != x || sector.y != y || sector.z != z) {
			broad->set_transform(Transform3D(Basis(), Vector3(4*x + 2, 2*y + 1, 4*z + 2)));
			sector = {x, y, z, tick, space->intersect_shape(broad, 1).is_empty()};
		}
		if (sector.clear) return true;
		const auto &sweep = flat(motion).length_squared() <= .09f * .09f ? corridor : clearance;
		sweep->set_transform(Transform3D(Basis(), center));
		return space->intersect_shape(sweep, 1).is_empty();
	}

	bool supported_step(PhysicsDirectSpaceState3D *space, Vector3 at, Vector3 &end, Vector3 &up, Route *route = nullptr) {
		const Vector3 vertical(0, 1, 0);
		Vector3 ground = end, normal;
		const bool on_sand = floor.march_floor(ground, normal);
		if (on_sand && std::abs(ground.y - at.y) <= .15f) {
			// A formation slot can start on the steep side of a ridge.
			// Permit sliding down the grade, never climbing up its face.
			const bool downhill = up.y < .707107f && ground.y < at.y && flat(ground - at).dot(normal) > 0;
			if (sector_clear(space, (at + ground) * .5f + vertical * STANDARD.z, ground - at)) {
				// Nothing but indexed sand in the sweep. A rejected grade
				// cannot acquire a bridge or a second floor from Jolt here.
				if (!downhill && normal.y < .707107f) return false;
				end = ground;
				up = normal;
				return true;
			}
		}
		// Keep the full corridor check above, including the edges of
		// the step. Only the vertical probe below can be reused.
		if (route && route->rock >= 0) {
			if (route->from == at && route->refused == end && isolated(space, route->rock, end)) return false;
			route->rock = -1;
		}
		// Bridges and the transit ramp are separate colliders. Seat the
		// actual combat capsule on the first support below the step.
		const Vector3 start = end + vertical * (STANDARD.z + STEP_LIFT);
		capsule->set_transform(Transform3D(Basis(), start));
		capsule->set_motion(Vector3());
		if (!space->intersect_shape(capsule, 1).is_empty()) return false;
		capsule->set_motion(-vertical * STEP_DOWN);
		const auto sweep = space->cast_motion(capsule);
		if (sweep.size() < 2 || sweep[0] >= 1) return false;
		capsule->set_motion(Vector3());
		capsule->set_transform(Transform3D(Basis(), start - vertical * (STEP_DOWN * sweep[1] + SEAT_DEPTH)));
		const Dictionary rest = space->get_rest_info(capsule);
		if (rest.is_empty()) return false;
		normal = rest["normal"];
		if (normal.y < .707107f) {
			if (route) {
				const int index = register_rock(rest);
				if (index >= 0 && isolated(space, index, end)) {
					route->from = at;
					route->refused = end;
					route->rock = index;
				}
			}
			return false;
		}
		end.y += STEP_LIFT - STEP_DOWN * sweep[0];
		up = normal;
		return true;
	}

	PackedVector3Array route_step(double delta, const PackedVector3Array &state, const PackedInt64Array &targets, int robots) {
		PackedVector3Array hits;
		const int fixed = 2 + int(sections.size());
		if (routes.empty() || routes.size() != walkers.size() || world.is_null() || !(delta > 0 && delta <= .017) ||
				robots < 0 || targets.size() < int64_t(fixed) + robots || state.size() != 2 * targets.size() - fixed) return hits;
		PhysicsDirectSpaceState3D *space = world->get_direct_space_state();
		if (!space) return hits;
		auto &timer = costs_by_role;
		timer.begin();
		if (timer.enabled) ++timer.steps;
		if (tick % 6 == 0 || spacing_dirty) rebuild_spacing();
		plans.resize(walkers.size());
		for (int j = 0; j < fixed - 2; ++j) {
			Section &s = sections[j];
			const Vector3 flags = state[j+2];
			s.blocking = flags.x != 0;
			s.vulnerable = flags.y > 0 && flags.z == 0;
			costs[j] = Vector3(s.at.x, s.blocking ? 7 + 3.5f * flags.y : 0, s.outer);
		}
		const Vector3 vertical(0, 1, 0), combat = layout[0], timing = layout[1], vision = layout[2];
		player = state[0];
		const Vector3 eye = player + vertical * state[1].y;
		Vector3 *live = points.ptrw();
		for (size_t i = 0; i < walkers.size(); ++i) {
			Walker &w = walkers[i];
			if (w.detailed) continue;
			Route &r = routes[i];
			if (r.generation != ids[i]) {
				r = Route{};
				r.generation = ids[i];
				r.sight = (i % 37 % 7) * .018;
				r.delay = .25;
				w.next = tick;
				seat_start(space, i, live[i]);
				if (mixed && (w.kind == K_REAPER || w.kind == K_STAR) && roles[i].path.is_empty()) r.stage = FRONT;
			}
			const Vector3 head = role_head(i);
			plans[i] = Order{};
			plans[i].goal = live[i];
			plans[i].previous = r.stage;
			w.windup = MAX(0., w.windup - delta);
			w.strike_left = MAX(0., w.strike_left - delta);
			r.delay = MAX(0., r.delay - delta);
			r.search = MAX(0., r.search - delta);
			r.sight -= delta;
			if (!state[1].x) {
				r.visible = false;
				r.search = 0;
			} else if (r.sight <= 0) {
				r.sight = .13;
				const real_t range = (w.kind == K_SHOOTER ? role_types[K_SHOOTER].sight : state[1].z) * (r.visible ? vision.x : 1);
				r.visible = head.distance_squared_to(eye) <= range*range && clear_line(space, head, eye);
				if (r.visible) {
					r.last = player;
					r.search = vision.y;
				}
			}
		}
		timer.add(timer.decisions);
		if (mixed) {
			if (!shields.empty()) index_shields();
			for (int i = 0; i < ids.size(); ++i)
				if (ids[i] && walkers[i].kind) prepare_role(space, i, plans[i], state[1].x != 0, delta);
			if (spacing_dirty) rebuild_spacing();
			timer.add(timer.abilities);
		}
		for (int i = 0; i < ids.size(); ++i) {
			if (!ids[i]) continue;
			Order &plan = plans[i];
			if (plan.engaged || !plan.pursue) continue;
			const Route &r = routes[i];
			if (r.search <= 0) continue;
			const auto &w = walkers[i];
			const Vector3 at = live[i], head = role_head(i);
			const real_t reach = mixed ? role_types[w.kind].reach : timing.z;
			Vector3 &goal = plan.goal, &facing = plan.facing;
			int &target = plan.target;
			bool &engaged = plan.engaged;
			const Vector3 p = r.visible ? player : r.last;
			const real_t d = flat(p - at).length_squared();
			if (std::abs(p.y - at.y) <= 1.55f) {
				if (r.visible && d <= reach*reach && head.distance_to(eye) <= reach + 1.1f && clear_line(space, head, eye)) {
					facing = flat(p - at);
					target = 0;
					engaged = true;
				} else if (r.stage < RAMP && (r.visible || d >= .30f)) {
					goal = p;
					engaged = true;
				}
			}
		}
		timer.add(timer.decisions);
		if (mixed) {
			for (int i = 0; i < ids.size(); ++i)
				if (ids[i] && walkers[i].kind) finish_role(space, i, plans[i], delta, layout[11 + 3*sections.size() + i].z);
			timer.add(timer.abilities);
		}
		for (int i = 0; i < ids.size(); ++i) {
			Walker &w = walkers[i];
			if (!ids[i] || w.buried) continue;
			Route &r = routes[i];
			Order &plan = plans[i];
			plan.start = live[i];
			const Vector3 at = plan.start, head = role_head(i);
			const Vector3 offset = layout[11 + 3*sections.size() + i];
			const real_t reach = mixed ? role_types[w.kind].reach : timing.z;
			const real_t stand = mixed ? role_types[w.kind].stand : 1.02f;
			Vector3 &goal = plan.goal, &facing = plan.facing;
			int &target = plan.target;
			bool &engaged = plan.engaged;
			if (!engaged && !w.kind && r.stage == INSIDE) {
				int best = -1;
				real_t limit = vision.z * vision.z;
				for (int j = 0; j < robots; ++j) {
					const real_t d = at.distance_squared_to(state[fixed + 2*j]);
					if (d < limit) { best = j; limit = d; }
				}
				if (best >= 0 && std::abs(state[fixed + 2*best].y - at.y) <= 1.2f &&
						clear_line(space, head, state[fixed + 2*best + 1])) {
					const Vector3 p = state[fixed + 2*best];
					engaged = true;
					if (limit <= reach*reach) {
						facing = flat(p - at);
						target = fixed + best;
					} else goal = p;
				}
			}
			if (!engaged) switch (r.stage) {
				case INCOMING:
					if (flat(goals[i] - at).length_squared() < entry_tolerance(i)) next_entry(i);
					else goal = goals[i];
					break;
				case FRONT:
				case APPROACH:
				case CROSS: {
					if (r.stage == FRONT || (r.stage == APPROACH && sections[r.wall].blocking)) {
						r.update -= delta;
						if (r.update <= 0 || r.wall < 0) {
							r.update = .44;
							const int next = assault_wall(at.x, !r.past, tanks[i]);
							if (r.stage == FRONT) r.wall = next;
							else if (!sections[next].blocking) {
								r.wall = next;
								r.stage = FRONT;
								break;
							}
						}
					}
					const Section &s = sections[r.wall];
					const real_t depth = r.stage == CROSS ? -(s.gate ? 2.4f : layout[3].y) :
							(r.stage == FRONT ? MAX(layout[3].x, stand) : stand) + offset.z;
					Vector3 p = s.at + s.out * depth + Vector3(s.out.z, 0, -s.out.x) * offset.x;
					if (s.gate) p.x = CLAMP(p.x, -1.13f, 1.13f);
					const real_t d = flat(p - at).length();
					if (r.stage == CROSS) {
						if (s.blocking && (at - s.at).dot(s.out) > -.45f) r.stage = APPROACH;
						else if (d <= .22f) {
							r.past = true;
							r.update = 0;
							if (s.outer) {
								r.breach = r.wall;
								r.wall = s.gate && !tanks[i] ? inner_gate : assault_wall(at.x, false, tanks[i]);
								r.stage = APPROACH;
							} else if (!s.gate && at.y < layout[4].y - .85f) return_to_gate(r, at, tanks[i]);
							else r.stage = INSIDE;
						} else {
							goal = p;
							if (s.vulnerable && !s.blocking && at.distance_to(s.at) < 1.2f) target = 2 + r.wall;
						}
					} else if (r.stage == FRONT && d < .38f) r.stage = APPROACH;
					else if (r.stage == APPROACH && d <= .20f) {
						if (s.blocking || s.vulnerable) target = 2 + r.wall;
						if (s.blocking) facing = -s.out;
						else { r.stage = CROSS; r.blocked = 0; }
					} else if (s.gate && at.z >= s.at.z - .20f && std::abs(at.x) > 1.14f) {
						const real_t edge = MAX(s.at.z + 1.30f, sections[outer_gate].at.z + 1.55f);
						if (at.z < edge - .24f) goal.z = edge;
						else goal.x = CLAMP(p.x, -.85f, .85f);
					} else goal = p;
					break;
				}
				case INSIDE: {
					if (r.wall == inner_gate && at.y < layout[4].y - .30f) {
						goal = layout[9];
						goal.x = CLAMP(at.x, -.50f, .50f);
						break;
					}
					real_t closest = 10.24f;
					for (int j = fixed + robots; w.kind != K_CRUSHER && j < targets.size(); ++j) {
						const Vector3 mount = state[2*j - fixed];
						if (!mount.y || mount.x < 0 || mount.x >= sections.size()) continue;
						const Vector3 foot = ramp_point(sections[int(mount.x)], layout[10].x);
						const real_t d = foot.distance_squared_to(at);
						if (d < closest && clear_line(space, head, foot + vertical * .55f, 1)) {
							closest = d;
							r.gun = targets[j];
							r.wall = int(mount.x);
							r.stage = RAMP;
						}
					}
					if (r.stage == RAMP) break;
					Vector3 face = at.clamp(layout[5], layout[6]);
					face.y = layout[4].y;
					if (flat(face - at).length() <= reach) {
						facing = flat(face - at);
						target = 1;
					} else goal = around_warehouse(at, face + Vector3(0, 0, .73f));
					break;
				}
				case TRANSIT: {
					const real_t approach = MAX(28.f, r.exit.z + 1.65f);
					const Vector3 waypoints[] = {r.exit, Vector3(r.exit.x, 0, approach), Vector3(0, 0, approach),
							sections[outer_gate].at + Vector3(0, 0, 2.15f)};
					if (flat(waypoints[r.waypoint] - at).length_squared() > .13f) goal = waypoints[r.waypoint];
					else if (++r.waypoint == 4) {
						r.past = false;
						r.wall = outer_gate;
						r.stage = APPROACH;
						r.update = .44;
					}
					break;
				}
				case RAMP: {
					const Section &s = sections[r.wall];
					const real_t depth = -(at - s.at).dot(s.out);
					const Vector3 foot = ramp_point(s, layout[10].x);
					int gun = -1;
					for (int j = fixed + robots; j < targets.size(); ++j)
						if (targets[j] == r.gun) gun = j;
					if (gun < 0 && at.y < .08f) r.stage = INSIDE;
					else if (gun >= 0 && at.y < .08f && flat(at - foot).length() > .20f) goal = foot;
					else if (gun < 0 || depth > 1.44f) {
						const real_t next = Math::move_toward(depth, gun < 0 ? layout[10].x : 1.36f, real_t(role_speed(i) * w.leg_factor * delta * .72));
						live[i] = ramp_point(s, next) + vertical * .035f;
						facing = flat(live[i] - at);
					} else {
						const Vector3 aim = state[2*gun - fixed + 1];
						facing = flat(aim - at);
						if (clear_line(space, head, aim, 1)) target = gun;
					}
					break;
				}
				case LEDGE: {
					const Section &s = sections[r.wall];
					real_t closest = INFINITY, order = INFINITY;
					for (int j = fixed + robots; s.blocking && j < targets.size(); ++j) {
						const Vector3 mount = state[2*j - fixed];
						if (mount.x != r.wall) continue;
						const real_t d = at.distance_squared_to(state[2*j - fixed + 1] - vertical * .58f);
						if (d < closest || (d == closest && mount.z < order)) {
							target = j;
							closest = d;
							order = mount.z;
						}
					}
					if (target >= 0) facing = -s.out;
					else {
						Vector3 edge = s.at - s.out * layout[3].y;
						edge.y = at.y;
						live[i] = at.move_toward(edge, real_t(role_speed(i) * w.leg_factor * delta));
						if (live[i].distance_to(edge) < .10f) r.stage = DROP;
					}
					break;
				}
				case DROP: {
					const Section &s = sections[r.wall];
					const Vector3 from = at + vertical * .12f, to = at - vertical * 8;
					sight->set_from(from);
					sight->set_to(to);
					sight->set_collision_mask(1);
					const Dictionary hit = space->intersect_ray(sight);
					Vector3 landing = at, normal;
					if (!hit.is_empty()) landing = hit["position"];
					else if (!floor.march_floor(landing, normal)) break;
					live[i].y = Math::move_toward(at.y, landing.y + .035f, real_t(delta * 6.2));
					if (live[i].y <= landing.y + .04f) {
						r.stage = (at - s.at).dot(s.out) < 0 ? (s.outer ? FRONT : INSIDE) : APPROACH;
						r.update = 0;
					}
					break;
				}
			}
			if (w.kind == K_TANK) screen_swarm(i, plan);
		}
		timer.add(timer.decisions);
		for (int i = 0; i < ids.size(); ++i) {
			Walker &w = walkers[i];
			if (!ids[i] || w.buried) continue;
			Route &r = routes[i];
			const Order &plan = plans[i];
			const Stage previous = plan.previous;
			const Vector3 at = plan.start, head = at + vertical * w.aim_y;
			const Vector3 goal = plan.goal;
			Vector3 facing = plan.facing;
			const int target = plan.target;
			const bool engaged = plan.engaged;
			const Vector4 shape = role_capsule(i);
			w.destination = goal;
			Vector3 path = flat(goal - at);
			const bool detour = !plan.confined && !plan.charge && (at.z > layout[3].z || r.stage == INSIDE) && path.length_squared() > .8f;
			if (r.current < r.count && (!detour || flat(r.detour_goal - goal).length_squared() > 16)) r.count = 0;
			if (r.current < r.count && flat(r.detour[r.current] - at).length_squared() < .20f) ++r.current;
			if (r.current < r.count) path = flat(r.detour[r.current] - at);
			const real_t remaining = path.length();
			w.velocity = Vector3();
			if (remaining > .0001f) {
				const Vector3 direction = path / remaining;
				if (tick >= w.next || r.stage != INCOMING || engaged || r.count > 0) {
					w.gait = direction;
					if (!plan.direct && !plan.confined && r.current >= r.count && (r.stage <= APPROACH || r.stage == INSIDE)) {
						const real_t blend = Math::smoothstep(.48f, 1.85f, remaining);
						if (blend > 0) w.gait = direction.lerp(grid->steer(points, epoch, ids[i], tanks[i], at, direction), blend);
					}
					w.next = tick + (w.gait != direction || w.up.y < .95f || remaining < 40 ? 1 : remaining < 90 ? 4 : 12);
				}
				real_t rate = plan.charge ? plan.charge : role_speed(i) * w.leg_factor;
				if (!engaged && !plan.confined && r.stage == INCOMING && w.rate > 1 && w.hp >= w.max_hp && w.leg_factor == 1) {
					const real_t blend = Math::smoothstep(220.f, 248.f, at.z) * Math::smoothstep(0.f, 14.f, w.exit_z - at.z) *
							(state[1].x ? Math::smoothstep(combat_radius, combat_radius + 30.f, at.distance_to(player)) : 1.f);
					rate *= 1 + (w.rate - 1) * blend;
				}
				const bool incoming = mixed && detour && !engaged && r.stage == INCOMING;
				const real_t stride = MIN(real_t(rate * delta), remaining);
				const bool stalled = incoming && blocked_march(r, at, stride);
				const bool sliding = incoming && r.slide.distance > 0;
				const Vector3 gait = sliding ? r.slide.heading : w.gait;
				if (!plan.fixed_heading) facing = gait;
				const real_t yaw = w.yaw;
				if (shape.w) {
					// Probe a retreat with the last supported orientation.
					// The attempted turn may already put the prow in a wall.
					if (!stalled) face_role(i, facing, delta);
					facing = Vector3();
				}
				Vector3 motion = gait * stride;
				if (!sliding && shape == STANDARD && detour && r.stage == INCOMING) motion = rock_motion(i, motion);
				motion = shield_motion(i, at, motion);
				if (shape == STANDARD && motion.dot(w.up) < 0) motion = flat(vertical.cross(motion).cross(w.up).normalized() * motion.slide(w.up).length());
				Vector3 end = at + motion;
				if (stalled && escape_pocket(space, i, at, direction, stride, live[i])) {
					if (!shape.w && !plan.fixed_heading) facing = r.slide.heading;
				} else if (body_step(space, i, at, end, &r) || (sliding && downhill_step(space, i, at, motion, end))) {
					live[i] = end;
					if (sliding) r.slide.distance -= flat(end - at).length();
				} else {
					w.next = tick;
					if (shape.w) {
						w.yaw = yaw;
						if (sliding) {
							end = at + shield_motion(i, at, gait * stride);
							if (body_step(space, i, at, end, nullptr)) {
								live[i] = end;
								r.slide.distance -= flat(end - at).length();
							}
						}
					}
					const Vector3 center = at + vertical * shape.z;
					Vector3 normal;
					sight->set_from(center);
					sight->set_to(center + direction * MAX(.84f, shape.y * .5f + .27f));
					sight->set_collision_mask(clearance->get_collision_mask());
					const Dictionary hit = space->intersect_ray(sight);
					if (!hit.is_empty()) normal = flat(hit["normal"]).normalized();
					if (live[i] == at && normal.length_squared() > .1f && motion.dot(normal) < 0) {
						end = at + shield_motion(i, at, motion.slide(normal));
						if ((end - at).length_squared() > 1e-8f && body_step(space, i, at, end, nullptr)) live[i] = end;
					}
					if (live[i] == at && w.up.y < .707107f) {
						end = at + shield_motion(i, at, flat(w.up).normalized() * real_t(rate * delta));
						if (body_step(space, i, at, end, nullptr)) live[i] = end;
					}
					if (live[i] == at && !sliding && shape == STANDARD && detour && r.stage == INCOMING &&
							(!mixed || !shield_cells.test(at, [&](int j) { return j != i && at.distance_squared_to(points[j]) < 36.f; })))
						slide_rock(space, i, at, motion, live[i]);
					if (live[i] == at && sliding && escape_pocket(space, i, at, direction, stride, live[i]) && !shape.w && !plan.fixed_heading)
						facing = r.slide.heading;
					if (detour && (live[i] - at).dot(direction) < rate * delta * .38 && (r.stuck += delta) >= .40) {
						r.stuck = -.72;
						// Permanent wall contacts are handled by the breach
						// state machine. Only probe rock lanes on a slope,
						// in the open approach, or against a moving blocker.
						bool probe = hit.is_empty() || r.stage == INCOMING || r.stage == INSIDE;
						if (!probe) {
							Object *collider = hit["collider"];
							auto *body = Object::cast_to<PhysicsBody3D>(collider);
							probe = !body || (body->get_collision_layer() & (32 | 64)) || body->has_meta("assault_rock") ||
									body->get_meta("footstep_surface", StringName()) == Variant(StringName("sand"));
						}
						if (probe) bypass(space, r, at, goal, normal, tanks[i] ? shape.x + .14f : .63f);
					}
				}
				if (incoming && flat(live[i] - at).length_squared() > 1e-5f) r.slide.retreat = flat(at - live[i]);
				if (!detour || (live[i] - at).dot(direction) >= rate * delta * .38) r.stuck = 0;
			} else if (!shields.empty() && live[i] == at && r.stage < RAMP) {
				Vector3 end = at + shield_motion(i, at, Vector3());
				if (end != at && body_step(space, i, at, end, nullptr)) live[i] = end;
			}
			if (previous == CROSS && r.stage == CROSS && !engaged && !sections[r.wall].gate) {
				if (remaining - flat(goal - live[i]).length() > .015f) r.blocked = 0;
				else if ((r.blocked += delta) > .65) return_to_gate(r, live[i], tanks[i]);
			}
			if (previous != r.stage) w.next = tick;
			w.velocity = (live[i] - at) / real_t(delta);
			w.moving = flat(w.velocity).length_squared() > .0001f;
			w.inside = r.stage == INSIDE || r.stage == RAMP;
			w.airborne = r.stage == DROP;
			face_role(i, facing, delta);
			const Vector3 up = Basis(vertical, w.yaw).xform_inv(w.up);
			const Vector2 slope(Math::atan2(up.z, up.y), -Math::atan2(up.x, up.y));
			w.tilt = w.tilt.lerp(slope.limit_length(.59f), real_t(delta * 8.5));
			// During the backing step the ram still faces its victim.
			const bool backing = w.kind == K_RAM && plan.fixed_heading && !plan.charge;
			w.stride += flat(live[i] - at).length() / (backing ? -1.36 : 1.36);
			if (rig_for(i).articulated) {
				const real_t load = w.airborne ? 0.f : Math::smoothstep(.02f, .85f, flat(w.velocity).length());
				w.walk_weight = Math::move_toward(w.walk_weight, load, real_t(9. * delta));
			}
			if (target < 0 || r.target != targets[target]) {
				r.target = 0;
				w.windup = 0;
			}
			bool started = false;
			if (target >= 0) {
				const double power = strike(r.target != 0, r.delay, w.windup, mixed ? role_power(i) : combat.x, w.tail_disabled ? combat.y : 1);
				if (power < 0) {
					started = true;
					r.target = targets[target];
					w.windup = timing.x;
					r.delay = MAX(combat.z, timing.x + timing.y);
				} else if (power > 0) {
					r.target = 0;
					w.strike_left = timing.y;
					hits.push_back(Vector3(target, power, i));
					hits.push_back(head - Basis(vertical, w.yaw).get_column(2) * .67f);
				}
			}
			if (w.kind == K_REAPER) reaper_pose(i, started);
		}
		if (!storms.empty()) index_veils();
		timer.add(timer.movement);
		++tick;
		return hits;
	}
