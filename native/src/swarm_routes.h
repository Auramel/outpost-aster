// Included in AsterSwarmMarch. World queries stay on the physics thread.
	static void bind_routes() {
		bind_roles();
		ClassDB::bind_method(D_METHOD("_rock_changed"), &AsterSwarmMarch::rock_changed);
		ClassDB::bind_method(D_METHOD("route_clear", "pose", "extents", "center", "outward", "plane", "hulls"), &AsterSwarmMarch::route_clear);
		ClassDB::bind_method(D_METHOD("route_setup", "layout", "walls", "perimeter"), &AsterSwarmMarch::route_setup);
		ClassDB::bind_method(D_METHOD("route_valley", "guides", "throat"), &AsterSwarmMarch::route_valley);
		ClassDB::bind_method(D_METHOD("route_step", "delta", "state", "targets", "robots", "crew"), &AsterSwarmMarch::route_step, DEFVAL(0));
		ClassDB::bind_method(D_METHOD("route_resume", "id", "position", "wall"), &AsterSwarmMarch::route_resume);
		ClassDB::bind_method(D_METHOD("route_info", "slot"), &AsterSwarmMarch::route_info);
	}

	enum Stage { INCOMING, FRONT, APPROACH, CROSS, INSIDE, TRANSIT, RAMP, LEDGE, DROP };
	struct Pocket {
		Vector3 anchor, heading, retreat, barrier;
		real_t traveled = 0, distance = 0, remaining = 0;
		int check = 0, retry = 0, attempt = 0;
		int watch = 0, waypoint = -1, contact = 0;
	};
	struct Route {
		int64_t generation = 0, target = 0, gun = 0;
		Stage stage = INCOMING;
		int wall = -1, breach = -1, waypoint = 0;
		int lane_wall = -1, lane_check = 0, redirect = 0, yield_until = 0;
		real_t lane = 0, next_look = 0, flank = 0;
		bool past = false, visible = false, new_seat = false;
		bool sand_changed = false;
		Vector2 sand_intent;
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
		bool blocking = false, vulnerable = false, destroyed = false;
		int sample = -1, waiting = 0;
		int terrace = -1;
	};
	std::vector<Route> routes;
	std::vector<Section> sections;
	int outer_gate = -1, inner_gate = -1;
	PackedVector3Array layout, costs, outline;
	Ref<PhysicsRayQueryParameters3D> sight;
	Ref<PhysicsShapeQueryParameters3D> capsule, broad, corridor;
	struct Sector {
		int x = 0, y = 0, z = 0, frame = -1;
		bool clear = false, wide = false;
	};
	std::vector<Sector> sectors, districts;
	Ref<PhysicsShapeQueryParameters3D> district_probe;
	Ref<PhysicsShapeQueryParameters3D> sector_box, district_box, field_box;
	bool box_cover = false;

	// Reuse the authored box type without altering a shared shape, the
	// original clearance query, or the sphere used in route planning.
	Ref<PhysicsShapeQueryParameters3D> cover_box(Vector3 size) const {
		const Ref<Resource> shape = clearance->get_shape();
		if (shape.is_null() || !shape->is_class("BoxShape3D")) return {};
		const Ref<Resource> box = shape->duplicate();
		if (box.is_null() || box == shape || box->get_rid() == shape->get_rid()) return {};
		box->set("size",size);
		if (Vector3(box->get("size")) != size || !(double(box->get("margin")) <= .05)) return {};
		Ref<PhysicsShapeQueryParameters3D> probe;
		probe.instantiate();
		probe->set_shape(box);
		probe->set_collision_mask(clearance->get_collision_mask());
		probe->set_exclude(clearance->get_exclude());
		return probe;
	}

	bool standard_cover() const {
		if (sector_box.is_null() || district_box.is_null() || field_box.is_null()) return false;
		const Ref<Resource> shape = clearance->get_shape();
		return shape.is_valid() && shape->is_class("BoxShape3D") &&
				clearance->get_shape_rid() == shape->get_rid() &&
				Vector3(shape->get("size")) == Vector3(1.34f,1.58f,1.34f) &&
				clearance->get_margin() == 0 && clearance->get_motion() == Vector3() &&
				clearance->is_collide_with_bodies_enabled() && !clearance->is_collide_with_areas_enabled() &&
				clearance->get_collision_mask() == corridor->get_collision_mask() &&
				clearance->get_exclude() == corridor->get_exclude();
	}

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
#include "swarm_density.h"
#include "swarm_valley.h"
	std::vector<Order> plans;

	// Predict the first terrain probe, never the displacement that will be
	// committed. The scene thread still chooses goals and gait, resolves
	// live neighbours in slot order and checks all world sweeps.
	static Vector3 sand_motion(Vector3 motion, Vector3 up) {
		if (motion.dot(up) < 0)
			motion = flat(Vector3(0,1,0).cross(motion).cross(up).normalized() * motion.slide(up).length());
		return motion;
	}

	struct GroundBatch {
		static constexpr size_t LANES = 3, CHUNK = 32, MIN_WORK = 384;
		struct Probe {
			int slot;
			int64_t id;
			Vector3 at, up, motion;
			Vector4 shape;
			real_t yaw;
			Vector3 end;
			SandMesh::Hit hit;
		};
		std::atomic<size_t> published[LANES]{};
		const SandMesh *mesh = nullptr;
		std::vector<Probe> work, next;
		size_t cursor = 0;
		int64_t group = -1;

		// Workers read a numeric snapshot and the immutable sand index.
		// One writer per strip of probes, no pointers to live arrays,
		// no physics server, animation metadata, scene objects or RNG.
		static void solve(void *context, uint32_t lane) {
			auto &b = *static_cast<GroundBatch *>(context);
			for (size_t j = lane * CHUNK; j < b.work.size(); j += CHUNK * LANES) {
				const size_t limit = std::min(j + CHUNK, b.work.size());
				for (size_t i = j; i < limit; ++i) {
					Probe &p = b.work[i];
					const bool standard = p.shape == STANDARD;
					p.end = p.at + (standard ? sand_motion(p.motion,p.up) : p.motion);
					if (standard) {
						p.hit.point = p.end;
						p.hit.code = b.mesh->march_floor(p.hit.point,p.hit.normal) ? SandMesh::OK : SandMesh::GAP;
					} else {
						p.hit = b.mesh->step(p.at,flat(p.end-p.at),p.up,p.shape,p.yaw);
					}
				}
				b.published[lane].store(limit,std::memory_order_release);
			}
		}

		// Launch only a complete batch from the preceding route step.
		// Return whether to collect fresh candidates for the next one.
		bool launch(const SandMesh &sand, WorkerThreadPool *pool) {
			if (!pool || next.size() < MIN_WORK) {
				next.clear();
				return pool != nullptr;
			}
			work.swap(next);
			next.clear();
			cursor = 0;
			mesh = &sand;
			for (auto &limit : published) limit.store(0,std::memory_order_relaxed);
			group = pool->add_native_group_task(solve,this,int(LANES),int(LANES),true);
			return group >= 0;
		}

		// Treat signed zero as significant too. A representation mismatch
		// can only cause a synchronous retry, never a tolerance-based hit.
		template <typename T> static bool identical(const T &a, const T &b) {
			return std::memcmp(&a,&b,sizeof(T)) == 0;
		}

		const SandMesh::Hit *lookup(int i, int64_t id, Vector3 at, Vector3 end, Vector3 up,
				Vector4 shape, real_t yaw) {
			// Slot numbers and generation tags are immutable. Read a worker's
			// output only after the release of the complete matching chunk.
			while (cursor < work.size() && work[cursor].slot < i) ++cursor;
			if (cursor == work.size() || work[cursor].slot != i) return nullptr;
			const size_t index = cursor++;
			if (published[index / CHUNK % LANES].load(std::memory_order_acquire) <= index) return nullptr;
			const Probe &p = work[index];
			if (p.id != id || !identical(p.at,at) || !identical(p.up,up) || !identical(p.end,end) ||
					!identical(p.shape,shape) || (shape != STANDARD && !identical(p.yaw,yaw))) return nullptr;
			return &p.hit;
		}

		void schedule(int i, int64_t id, Vector3 at, Vector3 up, Vector3 motion, Vector4 shape,
				real_t yaw, real_t old_yaw, Route &route) {
			// Skip speculation on a continuously changing stride or turn.
			// Compare pre-slope intents at a common origin, so a change of
			// grade does not by itself suppress a useful prediction. Keep
			// the first change and resume immediately on a repeated stride.
			const bool changed = at.x + route.sand_intent.x != at.x + motion.x ||
					at.z + route.sand_intent.y != at.z + motion.z || (shape != STANDARD && old_yaw != yaw);
			const bool skip = changed && route.sand_changed;
			route.sand_intent = Vector2(motion.x,motion.z);
			route.sand_changed = changed;
			if (skip) return;
			next.push_back({i,id,at,up,motion,shape,yaw,{},{}});
		}

		void join(WorkerThreadPool *pool) {
			if (group >= 0) pool->wait_for_group_task_completion(group);
			group = -1;
			mesh = nullptr;
		}
	} ground_batch;

	WorkerThreadPool *ground_workers() const {
		if (walkers.size() < 768) return nullptr;
		// A large reserve may be empty or consist mostly of fliers.
		// The single-species fixture does not maintain living counts.
		if (mixed) {
			size_t ground = 0;
			for (int k = 0; k < KIND_COUNT; ++k)
				if (!air_kind(k)) ground += living[k];
			if (ground < GroundBatch::MIN_WORK) return nullptr;
		}
		return WorkerThreadPool::get_singleton();
	}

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
		ground_batch.next.clear();
		routes.clear();
		valley.clear();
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
		sector_box = cover_box(Vector3(6,4,6));
		district_box = cover_box(Vector3(10,6,10));
		field_box = cover_box(Vector3(18,6,18));
		sectors.assign(4096, Sector{});
		districts.assign(1024, Sector{});
		district_probe.instantiate();
		Ref<CapsuleShape3D> district;
		district.instantiate();
		district->set_height(14.6f);
		district->set_radius(7.3f);
		district_probe->set_shape(district);
		district_probe->set_collision_mask(clearance->get_collision_mask());
		district_probe->set_exclude(clearance->get_exclude());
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
		if (slides.size() < walkers.size()) slides.resize(walkers.size());
		slides[i] = RockSlide{};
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
			if (w.kind != K_REAPER && w.kind != K_STAR) {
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
		indexed = false;
		return true;
	}

	void return_to_gate(Route &r, Vector3 at, bool heavy) {
		// Once a breached wing has led to the high retaining shelf,
		// stop feeding an inbound stream into the returning column.
		// Repairs invalidate the observation for both affected bays.
		if (r.wall >= 0 && !sections[r.wall].gate && !sections[r.wall].outer &&
				!sections[r.wall].blocking && at.y < layout[4].y - .85f) {
			sections[r.wall].terrace = r.wall;
			if (r.breach >= 0 && !sections[r.breach].gate && !sections[r.breach].blocking)
				sections[r.breach].terrace = r.wall;
		}
		r.current = r.count = 0;
		r.slide.distance = 0;
		r.blocked = 0;
		if (heavy) {
			r.past = false;
			r.breach = -1;
			r.stage = FRONT;
			r.update = 0;
			return;
		}
		r.exit = at;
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

	// Cover all possible standard sweeps, including the corners of
	// the sector. One metre per side contains the clearance box
	// (.67, .79, .67) and short corridor (.565, .685, .565), even
	// allowing for a .05 m convex radius on the enclosing box.
	// Keep the low roof on open ground too. Increasing the radius
	// of a sphere would pick up the buried Hinterland slab.
	bool district_clear(PhysicsDirectSpaceState3D *space, Vector3 center) {
		const bool wide = box_cover && center.z >= 128.f;
		const real_t scale = wide ? .0625f : .125f;
		const int x = int(std::floor(center.x * scale)), y = int(std::floor(center.y * .25f)), z = int(std::floor(center.z * scale));
		const uint32_t key = uint32_t(x) * 73856093u ^ uint32_t(y) * 19349663u ^ uint32_t(z) * 83492791u;
		Sector &district = districts[key & (districts.size() - 1)];
		// Near and far districts can have identical integer coordinates.
		if (district.frame != tick || district.x != x || district.y != y || district.z != z || district.wide != wide) {
			const auto &probe = wide ? field_box : (box_cover ? district_box : district_probe);
			const int size = wide ? 16 : 8;
			probe->set_transform(Transform3D(Basis(), Vector3(size*x + size/2, 4*y + 2, size*z + size/2)));
			district = {x, y, z, tick, space->intersect_shape(probe, 1).is_empty(), wide};
		}
		return district.clear;
	}

	// Every 4 x 2 x 4 sector lies in one district. A positive result
	// always descends to the next test. Cache only within this tick.
	bool sector_clear(PhysicsDirectSpaceState3D *space, Vector3 center, Vector3 motion) {
		const int x = int(std::floor(center.x * .25f)), y = int(std::floor(center.y * .5f)), z = int(std::floor(center.z * .25f));
		const uint32_t key = uint32_t(x) * 73856093u ^ uint32_t(y) * 19349663u ^ uint32_t(z) * 83492791u;
		Sector &sector = sectors[key & (sectors.size() - 1)];
		if (sector.frame != tick || sector.x != x || sector.y != y || sector.z != z) {
			sector = {x, y, z, tick, walkers.size() >= 512 && district_clear(space,center)};
			if (!sector.clear) {
				const auto &probe = box_cover ? sector_box : broad;
				probe->set_transform(Transform3D(Basis(), Vector3(4*x + 2, 2*y + 1, 4*z + 2)));
				sector.clear = space->intersect_shape(probe, 1).is_empty();
			}
		}
		if (sector.clear) return true;
		const auto &sweep = flat(motion).length_squared() <= .09f * .09f ? corridor : clearance;
		sweep->set_transform(Transform3D(Basis(), center));
		return space->intersect_shape(sweep, 1).is_empty();
	}

	bool supported_step(PhysicsDirectSpaceState3D *space, Vector3 at, Vector3 &end, Vector3 &up, Route *route = nullptr,
			const SandMesh::Hit *prepared = nullptr) {
		const Vector3 vertical(0, 1, 0);
		Vector3 ground = end, normal;
		const bool on_sand = prepared ? prepared->code == SandMesh::OK : floor.march_floor(ground, normal);
		if (prepared && on_sand) {
			ground = prepared->point;
			normal = prepared->normal;
		}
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

	PackedVector3Array route_step(double delta, const PackedVector3Array &state, const PackedInt64Array &targets, int robots, int crew = 0) {
		PackedVector3Array hits;
		const int fixed = 2 + int(sections.size());
		if (routes.empty() || routes.size() != walkers.size() || world.is_null() || !(delta > 0 && delta <= .017) ||
				robots < 0 || crew < 0 || crew > GUARD_POSTS || targets.size() < int64_t(fixed) + robots + crew ||
				state.size() != 2 * targets.size() - fixed) return hits;
		const int personnel = fixed + robots;
		Vector3 low(INFINITY,INFINITY,INFINITY), high(-INFINITY,-INFINITY,-INFINITY);
		for (int j = 0; j < crew; ++j) {
			const auto p = state[2*(personnel+j)-fixed];
			low = low.min(p);
			high = high.max(p);
		}
		PhysicsDirectSpaceState3D *space = world->get_direct_space_state();
		if (!space) return hits;
		auto &timer = costs_by_role;
		timer.begin();
		if (timer.enabled) ++timer.steps;
		WorkerThreadPool *const workers = ground_workers();
		const bool predict = ground_batch.launch(floor,workers);
		if (valley_guide < valley.size()) valley_survey(space);
		if (tick % 6 == 0 || spacing_dirty) rebuild_spacing();
		plans.resize(walkers.size());
		for (int j = 0; j < fixed - 2; ++j) {
			Section &s = sections[j];
			const Vector3 flags = state[j+2];
			s.blocking = flags.x != 0;
			s.destroyed = flags.y <= 0;
			s.vulnerable = flags.y > 0 && flags.z == 0;
			costs[j] = Vector3(s.at.x, s.blocking ? 7 + 3.5f * flags.y : 0, s.outer);
		}
		for (Section &s : sections)
			if (s.terrace >= 0 && (s.blocking || sections[s.terrace].blocking)) s.terrace = -1;
		const Vector3 vertical(0, 1, 0), combat = layout[0], timing = layout[1], vision = layout[2];
		player = state[0];
		const Vector3 eye = player + vertical * state[1].y;
		Vector3 *live = points.ptrw();
		const int64_t *active = ids.ptr();
		const int count = int(walkers.size());
		const uint8_t *heavy = tanks.ptr();
		box_cover = count >= 512 && standard_cover();
		const Vector3 *offsets = layout.ptr() + 11 + 3*sections.size();
		for (size_t i = 0; i < walkers.size(); ++i) {
			Walker &w = walkers[i];
			if (w.detailed) continue;
			Route &r = routes[i];
			if (r.generation != active[i]) {
				r = Route{};
				r.generation = active[i];
				r.sight = (i % 37 % 7) * .018;
				r.delay = .25;
				w.next = tick;
				if (!ground_paused(i)) {
					seat_start(space, i, live[i]);
					r.new_seat = true;
				}
				if (mixed && (w.kind == K_REAPER || w.kind == K_STAR) && roles[i].path.is_empty()) r.stage = FRONT;
			}
			plans[i] = Order{};
			plans[i].goal = live[i];
			plans[i].previous = r.stage;
			w.windup = MAX(0., w.windup - delta);
			w.strike_left = MAX(0., w.strike_left - delta);
			r.delay = MAX(0., r.delay - delta);
			if (!state[1].x || (air_enabled && (carried(i) || flights[i].mode == LAUNCH))) {
				r.visible = false;
				r.search = 0;
				continue;
			}
			r.search = MAX(0., r.search - delta);
			r.sight -= delta;
			if (r.sight <= 0) {
				r.sight = .13;
				const Vector3 head = role_head(i);
				const real_t range = (air_kind(w.kind) ? air_sight : w.kind == K_SHOOTER ? role_types[K_SHOOTER].sight : state[1].z) * (r.visible ? vision.x : 1);
				r.visible = head.distance_squared_to(eye) <= range*range && clear_line(space, head, eye);
				if (r.visible) {
					r.last = player;
					r.search = vision.y;
				}
			}
		}
		timer.add(timer.decisions);
		tunnel_searches = 0;
		flank_searches = 0;
		passing_checks = 0;
		valley_probes = 0;
		density_start(space,live);
		timer.add(timer.movement);
		if (mixed) {
			if (!shields.empty()) index_shields();
			for (int i = 0; i < count; ++i) {
				if (!active[i] || !walkers[i].kind || air_kind(walkers[i].kind)) continue;
				prepare_role(space, i, plans[i], state[1].x != 0, delta);
				if (walkers[i].kind == K_TANK) density_unfold(space,i,live[i]);
			}
			if (spacing_dirty) rebuild_spacing();
			timer.add(timer.abilities);
		}
		for (int i = 0; i < count; ++i) {
			if (!active[i] || ground_paused(i)) continue;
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
			for (int i = 0; i < count; ++i)
				if (active[i] && walkers[i].kind && !air_kind(walkers[i].kind)) finish_role(space, i, plans[i], delta, offsets[i].z);
			timer.add(timer.abilities);
		}
		for (int i = 0; i < count; ++i) {
			Walker &w = walkers[i];
			if (!active[i] || w.buried || ground_paused(i)) continue;
			Route &r = routes[i];
			Order &plan = plans[i];
			plan.start = live[i];
			const Vector3 at = plan.start, head = role_head(i);
			const Vector3 offset = offsets[i];
			const real_t reach = mixed ? role_types[w.kind].reach : timing.z;
			const real_t stand = mixed ? role_types[w.kind].stand : 1.02f;
			Vector3 &goal = plan.goal, &facing = plan.facing;
			int &target = plan.target;
			bool &engaged = plan.engaged;
			// A guard in striking distance is a local contact. Never replace
			// an existing player pursuit, special action or assigned attack.
			if (crew && !engaged && plan.pursue && r.stage != DROP && !w.airborne) {
				const real_t radius = r.stage == INSIDE ? MAX(reach,vision.z) : reach;
				if (at.y >= low.y - 1.55f && at.y <= high.y + 1.55f &&
						at.z >= low.z - radius && at.z <= high.z + radius &&
						at.x >= low.x - radius && at.x <= high.x + radius) {
					real_t nearest = radius * radius;
					int best = -1;
					for (int j = personnel; j < personnel + crew; ++j) {
						const Vector3 p = state[2*j - fixed], aim = state[2*j - fixed + 1];
						const real_t d = flat(p - at).length_squared();
						if (d > nearest || std::abs(p.y - at.y) > 1.55f ||
								(d <= reach*reach && head.distance_squared_to(aim) > (reach + 1.1f)*(reach + 1.1f)) ||
								!clear_line(space,head,aim)) continue;
						nearest = d;
						best = j;
						if (r.target == targets[j]) break;
					}
					if (best >= 0) {
						const Vector3 p = state[2*best - fixed];
						engaged = true;
						if (nearest <= reach * reach) {
							facing = flat(p - at);
							target = best;
						} else goal = p;
					}
				}
			}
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
					if (density_arrived(space,i,at)) {
						next_entry(i);
						if (mixed && !valley.empty() && r.stage == INCOMING && roles[i].entry == roles[i].confined)
							valley_spread(i);
						if (mixed && r.stage == INCOMING) valley_bypass(space,i,at);
						if (mixed && w.kind == K_TANK) {
							density_unfold(space,i,live[i]);
							plan.start = goal = live[i];
						}
						// A rejoin includes a supported corner on the new
						// leg. Keep it through the route invalidation below.
						r.slide.distance = 0;
						r.slide.attempt = 0;
						if (r.stage == INCOMING && r.current < r.count && r.detour_goal == goals[i])
							goal = goals[i];
					} else goal = density_approach(i,at);
					break;
				case FRONT:
				case APPROACH:
				case CROSS: {
					if (r.stage == FRONT || (r.stage == APPROACH && sections[r.wall].blocking &&
							!(r.waypoint == 3 && sections[r.wall].gate))) {
						r.update -= delta;
						if (r.update <= 0 || r.wall < 0) {
							r.update = .44;
							const int next = assault_wall(at.x, !r.past, heavy[i]);
							if (r.stage == FRONT) r.wall = density_front(i,at,next);
							else if (!sections[next].blocking) {
								r.wall = next;
								r.stage = FRONT;
								break;
							}
						}
					}
					const Section &s = sections[r.wall];
					if (!heavy[i] && !s.gate && !s.blocking && (s.terrace >= 0 ||
							(r.breach >= 0 && sections[r.breach].terrace >= 0))) {
						if (s.outer) r.breach = r.wall;
						return_to_gate(r,at,false);
						break;
					}
					const real_t depth = r.stage == CROSS ? -(s.gate ? 2.4f : layout[3].y) :
							(r.stage == FRONT ? MAX(layout[3].x, stand) : stand) + offset.z;
					Vector3 p = s.at + s.out * depth + Vector3(s.out.z, 0, -s.out.x) * offset.x;
					p = density_frontage(space,i,s,at,p);
					const real_t d = flat(p - at).length();
					// The outer wings project ahead of the flank pass. A
					// walker may already be past its assembly line. Avoid
					// turning back into the approaching column in that case.
					const real_t along = (at-p).dot(s.out);
					const real_t across = std::abs((at-p).dot(Vector3(s.out.z,0,-s.out.x)));
					const bool aligned = !s.gate || std::abs(at.x) <= (s.outer || s.blocking ? 1.13f : .82f);
					// Once the jambs are open, a fighter already in the
					// mouth must keep moving inwards. A backward approach
					// correction here would pin the next two files.
					const bool mouth = s.gate && !s.blocking && std::abs(at.x) <= 2.5f &&
							at.z <= s.at.z + 3.f;
					if (mouth || (heavy[i] && s.gate && s.destroyed)) plan.direct = true;
					if (r.stage == CROSS) {
						if (s.blocking && (at - s.at).dot(s.out) > -.45f) r.stage = APPROACH;
						else if (d <= .22f || (s.gate && std::abs(at.x) <= 1.5f && at.z <= p.z + .2f) ||
								(!s.gate && along <= .2f && across < 1.24f)) {
							r.past = true;
							r.update = 0;
							if (s.outer) {
								r.breach = r.wall;
								r.wall = s.gate ? inner_gate : assault_wall(at.x, false, heavy[i]);
								r.stage = APPROACH;
							} else if (!s.gate && at.y < layout[4].y - .85f) return_to_gate(r, at, heavy[i]);
							else r.stage = INSIDE;
						} else {
							goal = p;
							if (s.gate && !s.outer && !aligned && at.z >= s.at.z - .4f) goal.z = at.z;
							if (mouth) goal.z = MIN(goal.z,at.z);
							if (s.vulnerable && !s.blocking && at.distance_to(s.at) < 1.2f) target = 2 + r.wall;
						}
					} else if (mouth && at.z <= s.at.z + 1.55f) {
						if (std::abs(at.x) <= 1.13f) {
							r.stage = CROSS;
							r.blocked = 0;
						} else goal.x = p.x;
					} else if (r.stage == FRONT && (d < .38f || (aligned && along <= .2f && across < 1.3f))) r.stage = APPROACH;
					else if (r.stage == APPROACH && (d <= .20f || (!s.blocking && aligned && across < 1.06f && along <= .4f))) {
						if (s.blocking || (s.vulnerable && d <= .20f)) target = 2 + r.wall;
						if (s.blocking) facing = -s.out;
						else { r.stage = CROSS; r.blocked = 0; }
					} else if (s.gate && at.z >= s.at.z - .20f && std::abs(at.x) > 1.14f) {
						const real_t edge = r.past ? s.at.z + 1.30f : MAX(s.at.z + 1.30f, sections[outer_gate].at.z + 1.55f);
						if (mouth) {
							goal.x = p.x;
							goal.z = MIN(at.z,s.at.z + 1.35f);
						} else if (at.z < edge - .24f) goal.z = edge;
						else {
							goal.x = CLAMP(at.x, -.85f, .85f);
							// A passenger released far up the valley is
							// still marching. A short lateral correction
							// alone cannot navigate around rocks there.
							if (r.stage == FRONT && at.z > 55.f) goal.z = at.z - 5.f;
						}
					} else goal = p;
					break;
				}
				case INSIDE: {
					// The leading shoulder can reach terrace height before
					// the capsule clears the end of the right-hand rail.
					// Clear the rail end with the trailing edge before turning.
					const Vector4 shell = role_capsule(i);
					const real_t tail = shell.w ? shell.y * .5f + shell.w : shell.x;
					const real_t top = layout[9].z - tail - .10f;
					if (r.wall == inner_gate && (at.y < layout[4].y - .30f || at.z > top + .06f)) {
						// Stay in the same file until the upper rail ends.
						// A correction spread over the full ramp can allow
						// local avoidance to press both leaders into a rail.
						plan.direct = true;
						goal = layout[9];
						goal.z = MAX(top,at.z - 1.2f);
						goal.x = heavy[i] ? 0.f : CLAMP(at.x,-.58f,.58f);
						break;
					}
					real_t closest = 10.24f;
					for (int j = personnel + crew; w.kind != K_CRUSHER && j < targets.size(); ++j) {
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
					// The crusher's tail would sweep back across the stair
					// if it struck the near edge of the seal from the corner.
					const bool giant = w.kind == K_CRUSHER && r.wall == inner_gate;
					if (giant) face.x = layout[4].x;
					const real_t aisle = giant ? face.x : layout[7].x + layout[8].x + shell.x;
					if (flat(face - at).length() <= reach) {
						facing = flat(face - at);
						target = 1;
					} else if (heavy[i] && r.wall == inner_gate && at.x < aisle - .10f) {
						// Clear the depot's front corner before turning into
						// the service aisle. Leave room for the full shell.
						goal = Vector3(aisle, at.y, layout[7].z + layout[8].z + shell.y * .5f);
						plan.direct = true;
						if (giant && at.x < shell.x) {
							// The long tail still straddles the last rail.
							plan.fixed_heading = true;
							facing = Vector3(.04f + .31f * Math::smoothstep(.2f,1.65f,at.x), 0, -1);
						}
					} else goal = around_warehouse(at, face + Vector3(0, 0, .73f));
					break;
				}
				case TRANSIT: {
					goal = transit_point(space,i,at,offset.x);
					if (r.waypoint == 3) {
						r.past = false;
						r.breach = -1;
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
					for (int j = personnel + crew; j < targets.size(); ++j)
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
					for (int j = personnel + crew; s.blocking && j < targets.size(); ++j) {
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
			// Aim the two extended hammers through the breach while taking
			// the last lateral step. Aiming at the next footstep sweeps
			// the outside wrist through the jamb.
			if (w.kind == K_CRUSHER && r.wall == outer_gate && sections[outer_gate].destroyed &&
					at.z < sections[outer_gate].at.z + 11.f && std::abs(at.x) < 1.6f && target < 0) {
				plan.fixed_heading = true;
				facing = Vector3(-at.x, 0, -6.f).normalized();
			}
			if (w.kind == K_TANK) screen_swarm(i, plan);
		}
		timer.add(timer.decisions);
		for (int i = 0; i < count; ++i) {
			Walker &w = walkers[i];
			if (!active[i] || w.buried || ground_paused(i)) continue;
			Route &r = routes[i];
			const Order &plan = plans[i];
			const Stage previous = plan.previous;
			const Vector3 at = plan.start, head = at + vertical * w.aim_y;
			const Vector3 old_up = w.up;
			Vector3 goal = plan.goal;
			// A stationary upright body cannot change its footprint.
			// A direct order can still be turned into a lateral yield.
			if (goal != at || live[i] != at || plan.direct || role_capsule(i).w) density_query(i);
			if (plan.direct && !plan.engaged && (r.stage == APPROACH || r.stage == CROSS) &&
					(r.wall == inner_gate || r.wall == outer_gate) && std::abs(at.x) > 1.13f)
				density_yield(i,at,goal);
			Vector3 facing = plan.facing;
			const int target = plan.target;
			const bool engaged = plan.engaged;
			const Vector4 shape = role_capsule(i);
			w.destination = goal;
			Vector3 path = flat(goal - at);
			const bool detour = !plan.confined && !plan.charge && (at.z > layout[3].z || r.stage == INSIDE) && path.length_squared() > .8f;
			if (r.next_look > 0 && at.z <= r.next_look && detour && !engaged && r.stage == INCOMING &&
					r.current >= r.count && r.slide.distance <= 0)
				density_departure(space,i,at,true);
			if (r.current < r.count && (!detour || flat(r.detour_goal - goal).length_squared() > 16)) r.count = 0;
			// A passenger released early may resume the front order on
			// the far side of the valley, outside the surveyed entry.
			const bool march = r.stage == INCOMING || (r.stage == FRONT && at.z > 55.f);
			if (detour && march && !engaged && (r.current < r.count || r.slide.distance > 0) &&
					r.slide.contact > tick && (tick + i) % 12 == 0) {
				// A temporary barrier may have gone away since the turn.
				// Only abandon a detour for a body-wide supported lane.
				if (lanes_clear(space, at, at + path.limit_length(12.f), shape.x + .04f)) {
					r.count = r.current = 0;
					r.slide.distance = 0;
					r.slide.contact = 0;
					r.slide.attempt = 0;
					w.next = tick;
				}
			}
			if (r.current < r.count && detour_arrived(space,r,at,goal,shape.x)) ++r.current;
			if (r.current < r.count) path = flat(r.detour[r.current] - at);
			// Turn now, before the next rank closes the shoulder. Keep
			// the original destination for rock bypasses and recovery.
			else if (r.flank && !engaged && r.stage == INCOMING && std::abs(path.x) > 1.f)
				path.z = MAX(path.z,-10.f);
			const real_t remaining = path.length();
			Vector3 predicted;
			const real_t old_yaw = w.yaw;
			w.velocity = Vector3();
			if (remaining > .0001f) {
				const Vector3 direction = path / remaining;
				if (tick >= w.next || r.stage != INCOMING || engaged || r.count > 0) {
					w.gait = direction;
					if (!plan.direct && !plan.confined && r.current >= r.count && (r.stage <= APPROACH || r.stage == INSIDE)) {
						const real_t blend = Math::smoothstep(.48f, 1.85f, remaining);
						if (blend > 0) w.gait = direction.lerp(grid->steer(points, epoch, active[i], heavy[i], at, direction), blend);
						if (!engaged && w.gait != direction) {
							const Vector3 rim = density_edge(i,at);
							const real_t drift = w.gait.dot(rim);
							if (drift > 0) w.gait -= rim * drift;
						}
					}
					w.next = tick + (w.gait != direction || w.up.y < .95f || remaining < 40 ? 1 : remaining < 90 ? 4 : 12);
				}
				real_t rate = plan.charge ? plan.charge : role_speed(i) * w.leg_factor;
				if (!engaged && !plan.confined && r.stage == INCOMING && w.rate > 1 && w.hp >= w.max_hp && w.leg_factor == 1) {
					const real_t blend = Math::smoothstep(220.f, 248.f, at.z) * Math::smoothstep(0.f, 14.f, w.exit_z - at.z) *
							(state[1].x ? Math::smoothstep(combat_radius, combat_radius + 30.f, at.distance_to(player)) : 1.f);
					rate *= 1 + (w.rate - 1) * blend;
				}
				// Single-species formations have the same physical contacts
				// and recovery requirements as mixed columns.
				const bool incoming = detour && !engaged && march;
				const real_t stride = MIN(real_t(rate * delta), remaining);
				// Spread the half-second probes over the formation.
				if (incoming && !r.slide.check) {
					r.slide.check = tick + 15 + i % 30;
					r.slide.anchor = at;
				}
				bool stalled = incoming && blocked_march(r, at, stride);
				if (incoming && r.stage == INCOMING && (stalled || (tick+i)%20 == 0) &&
						density_pass(space,i,at,direction,stalled)) stalled = false;
				// Rear ranks can be stationary in a valid queue. If there
				// is a supported unobstructed corridor behind the leader,
				// do not issue a long reverse walk across the next rank.
				// Let a lone walker crossing a stationary long hull
				// take a supported sidestep. Keep ordinary single-file
				// queues together as they round the same corner.
				bool crossing = stalled && !shape.w && r.stage == INCOMING && r.current < r.count &&
						ground_nearby.size() == 1 && !walkers[ground_nearby.front()].moving &&
						role_capsule(ground_nearby.front()).w && free_formation(i) &&
						direction.dot(flat(goal-at).normalized()) < .35f;
				// A deployed catapult can hold its firing position for
				// several volleys. A Bastion touching it must be able to
				// walk around it even on a clear, level approach.
				if (stalled && w.kind == K_TANK && r.stage == INCOMING) {
					const BodyAxis ahead = body_axis(i,at + path.limit_length(.30f));
					for (int j : ground_nearby) {
						if (walkers[j].kind != K_CATAPULT || roles[j].state == WALK || walkers[j].moving) continue;
						if (density_overlap(ahead,occupants[j].axis)) { crossing = true; break; }
					}
				}
				if (stalled && !crossing && w.up.y > .97f && !density_clear(i,at + path.limit_length(.30f)) &&
						lanes_clear(space,at,at+path.limit_length(4.f),shape.x + .04f)) {
					if (r.stage == INCOMING) density_flank(space,i,at,true);
					r.slide.attempt = 0;
					stalled = false;
				}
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
				if (!sliding && shape == STANDARD && detour && march) motion = rock_motion(i, motion);
				const bool on_ramp = plan.direct && ((r.wall == inner_gate && !engaged &&
						(r.stage == CROSS || r.stage == INSIDE)) ||
						(w.kind == K_RAM && ram_in_passage(at) && roles[i].state == LINE_UP));
				motion = density_motion(i, at, motion, !plan.charge && !plan.confined && !sliding && !on_ramp);
				if (predict && march && !engaged && !stalled && !sliding && !plan.charge)
					predicted = motion;
				if (shape == STANDARD) motion = sand_motion(motion,w.up);
				Vector3 end = at + motion;
				if (stalled && escape_pocket(space, i, at, direction, stride, live[i])) {
					if (!shape.w && !plan.fixed_heading) facing = r.slide.heading;
				} else if (motion.length_squared() < 1e-8f) {
					w.next = tick;
				} else if (body_step(space, i, at, end, &r) ||
						// A long shell fits below a low lintel on the ramp,
						// yet its tail can hit the ceiling at full step lift.
						// Sweep the actual grade with the same full capsule.
						(shape.w && r.stage == INSIDE && r.wall == inner_gate && plan.direct &&
							w.up.y > .707107f && motion.dot(w.up) < 0 &&
							pocket_step(space,i,at,motion,end,.012f - motion.dot(w.up) / w.up.y)) ||
						((sliding || (r.stage >= FRONT && r.stage <= CROSS && r.wall >= 0 &&
							!sections[r.wall].blocking && at.y > sections[r.wall].at.y + .22f)) &&
							downhill_step(space, i, at, motion, end))) {
					live[i] = end;
					if (sliding) r.slide.distance -= flat(end - at).length();
				} else {
					w.next = tick;
					if (shape.w) {
						// Steering back to the middle can swing the tail into
						// a rail. Try the step with the last supported yaw
						// before turning again on the next physics tick.
						const bool rail = r.stage == INSIDE && r.wall == inner_gate &&
								plan.direct && !plan.charge && w.yaw != yaw;
						w.yaw = yaw;
						if (sliding || rail) {
							end = at + density_motion(i, at, gait * stride);
							if (body_step(space, i, at, end, nullptr)) {
								live[i] = end;
								if (sliding) r.slide.distance -= flat(end - at).length();
							}
						}
					}
					// When the wall prevents a lateral yield, back out
					// of the recess along the jamb, under the same contact
					// and support tests as the regular forward stride.
					if (!shape.w && tick < r.yield_until && plan.direct && !engaged) {
						for (real_t side : {.7f, .0f, -.4f}) {
							const Vector3 back(at.x < 0 ? -side : side,0,1);
							end = at + density_motion(i,at,back.normalized() * stride);
							if (end.z <= at.z + stride * .15f || !body_step(space,i,at,end,nullptr)) continue;
							live[i] = end;
							facing = end - at;
							break;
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
						Vector3 tangent = motion.slide(normal);
						Object *obstacle = hit["collider"];
						if (incoming && obstacle && !obstacle->has_meta("assault_rock") &&
								obstacle->get_meta("footstep_surface", StringName()) != Variant(StringName("sand"))) {
							r.slide.contact = tick + 120;
							r.slide.barrier = normal;
							// A shallow angle towards the gap should not reduce
							// an unobstructed walk along the wall to a crawl.
							if (tangent.dot(direction) > 0 && tangent.length_squared() > .0025f * stride * stride)
								tangent = (tangent.normalized() + normal * .035f).normalized() * stride;
						}
						end = at + density_motion(i, at, tangent);
						if ((end - at).length_squared() > 1e-8f && body_step(space, i, at, end, nullptr)) live[i] = end;
					}
					if (live[i] == at && w.up.y < .707107f) {
						end = at + density_motion(i, at, flat(w.up).normalized() * real_t(rate * delta));
						if (body_step(space, i, at, end, nullptr)) live[i] = end;
					}
					if (live[i] == at && !sliding && shape == STANDARD && detour && march &&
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
						if (probe) bypass(space, r, at, goal, normal, heavy[i] ? shape.x + .14f : .63f);
					}
				}
				if (!detour || (live[i] - at).dot(direction) >= rate * delta * .38) r.stuck = 0;
			}
			face_role(i, facing, delta);
			density_commit(space, i, at, live[i], old_up);
			if (march && !engaged && detour && flat(live[i] - at).length_squared() > 1e-5f)
				r.slide.retreat = flat(at - live[i]);
			if (previous == CROSS && r.stage == CROSS && r.wall == inner_gate) {
				if (engaged || !plan.direct || at.z - live[i].z > .005f) r.blocked = 0;
				else r.blocked += delta;
			}
			if (previous == CROSS && r.stage == CROSS && !engaged && !sections[r.wall].gate) {
				if (remaining - flat(goal - live[i]).length() > .015f) r.blocked = 0;
				else if ((r.blocked += delta) > .65) {
					// Queueing behind a body at a breach is not a failed
					// climb. Retracing here would block the oncoming lane.
					r.blocked = 0;
					const Vector3 ahead = flat(goal - live[i]).limit_length(.25f);
					if (density_clear(i,live[i]+ahead)) return_to_gate(r,live[i],heavy[i]);
				}
			}
			if (previous != r.stage) w.next = tick;
			w.velocity = (live[i] - at) / real_t(delta);
			w.moving = flat(w.velocity).length_squared() > .0001f;
			if (predict && w.moving && predicted.length_squared() >= 1e-8f)
				ground_batch.schedule(i,active[i],live[i],w.up,predicted,shape,w.yaw,old_yaw,r);
			w.inside = r.stage == INSIDE || r.stage == RAMP;
			w.airborne = r.stage == DROP;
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
					const double period = w.kind == K_REAPER ? role_types[K_REAPER].period : combat.z;
					r.delay = MAX(period, timing.x + timing.y);
				} else if (power > 0) {
					r.target = 0;
					w.strike_left = timing.y;
					hits.push_back(Vector3(target, power, i));
					hits.push_back(head - Basis(vertical, w.yaw).get_column(2) * .67f);
				}
			}
			if (w.kind == K_REAPER) reaper_pose(i, started);
		}
		ground_batch.join(workers);
		timer.add(timer.movement);
		if (air_enabled) air_motion(space, delta);
		++tick;
		return hits;
	}
