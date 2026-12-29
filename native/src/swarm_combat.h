// Included in AsterSwarmMarch. The scene keeps generation-tagged handles only.
// The steering grid deliberately lags motion; rounds need a fresh index.
	struct Surface {
		Ref<TriangleMesh> triangles;
		AABB box;
	};
	std::vector<Surface> surfaces;
	PackedStringArray part_names;
	PackedInt32Array part_organs;
	PackedFloat32Array poses;
	int samples = 0;
	uint32_t generation = 0;
	std::unordered_map<uint64_t, int> buckets;
	std::vector<int> links;
	bool indexed = false;

	static void bind_combat() {
		ClassDB::bind_method(D_METHOD("artillery", "min_z", "max_z"), &AsterSwarmMarch::artillery);
		ClassDB::bind_method(D_METHOD("area_hits", "point", "normal", "amount", "radius", "penetration", "blast", "mask"), &AsterSwarmMarch::area_hits);
		ClassDB::bind_method(D_METHOD("rig", "poses", "triangles", "names", "organs", "samples"), &AsterSwarmMarch::rig);
		ClassDB::bind_method(D_METHOD("reindex"), &AsterSwarmMarch::reindex);
		ClassDB::bind_method(D_METHOD("decay", "delta"), &AsterSwarmMarch::decay);
		ClassDB::bind_method(D_METHOD("trace", "from", "to"), &AsterSwarmMarch::trace);
		ClassDB::bind_method(D_METHOD("handle", "slot"), &AsterSwarmMarch::handle);
		ClassDB::bind_method(D_METHOD("resolve", "id"), &AsterSwarmMarch::resolve);
		ClassDB::bind_method(D_METHOD("health", "id"), &AsterSwarmMarch::health);
		ClassDB::bind_method(D_METHOD("track", "id"), &AsterSwarmMarch::track);
		ClassDB::bind_method(D_METHOD("rank", "pivot", "reach", "radius", "front", "minimum", "penalty", "impacts"), &AsterSwarmMarch::rank);
		ClassDB::bind_method(D_METHOD("footsteps", "ear", "radius", "limit"), &AsterSwarmMarch::footsteps);
		ClassDB::bind_method(D_METHOD("population"), &AsterSwarmMarch::population);
	}

	int64_t handle(int slot) const {
		return slot >= 0 && slot < ids.size() ? ids[slot] : 0;
	}

	int resolve(int64_t id) const {
		uint32_t code = uint32_t(id);
		if (id <= 0 || !code || code > ids.size()) return -1;
		int slot = int(code) - 1;
		return ids[slot] == id ? slot : -1;
	}

	double health(int64_t id) const {
		int i = resolve(id);
		return i < 0 ? 0 : walkers[i].hp;
	}

	PackedVector3Array track(int64_t id) const { return aim(resolve(id)); }

	static int cell_at(real_t v) { return int(std::floor(v * .25f)); }
	static uint64_t key_at(int x, int z) { return (uint64_t(uint32_t(x)) << 32) | uint32_t(z); }

	void reindex() {
		buckets.clear();
		links.resize(walkers.size());
		for (int i = int(walkers.size()) - 1; i >= 0; --i) {
			if (!ids[i]) continue;
			Vector3 p = points[i];
			Walker &w = walkers[i];
			int half = int(w.stride * 2);
			w.contact = half != w.half_stride;
			w.half_stride = half;
			w.phase += (w.moving ? 15.2 : 4.2) / 60.;
			int &head = buckets[key_at(cell_at(p.x), cell_at(p.z))];
			links[i] = head;
			head = i + 1;
		}
		indexed = true;
	}

	template<class F>
	void visit(Vector3 a, Vector3 b, real_t radius, F accept) const {
		int x0 = cell_at(MIN(a.x,b.x) - radius), x1 = cell_at(MAX(a.x,b.x) + radius);
		int z0 = cell_at(MIN(a.z,b.z) - radius), z1 = cell_at(MAX(a.z,b.z) + radius);
		for (int x = x0; x <= x1; ++x) {
			for (int z = z0; z <= z1; ++z) {
				auto it = buckets.find(key_at(x, z));
				if (it == buckets.end()) continue;
				for (int i = it->second - 1; i >= 0; i = links[i] - 1)
					if (ids[i]) accept(i);
			}
		}
	}

	PackedInt32Array candidates(Vector3 a, Vector3 b, real_t radius, bool flat) const {
		PackedInt32Array result;
		if (flat) a.y = b.y = 0;
		const Vector3 d = b - a;
		const real_t length = d.length_squared();
		visit(a, b, radius, [&](int i) {
			Vector3 p = points[i] - a;
			if (flat) p.y = 0;
			const real_t t = length > 0 ? CLAMP(p.dot(d) / length, 0.f, 1.f) : 0;
			if ((p - d * t).length_squared() <= radius * radius) result.push_back(i);
		});
		result.sort();
		return result;
	}

	void kill(int i) {
		Walker &w = walkers[i];
		if (!ids[i]) return;
		w.hp = 0;
		w.corpse = points[i];
		w.fall_left = w.airborne ? 1.2 : fall_time;
		w.detailed = true;
		ids[i] = 0;
		points[i] = Vector3(INFINITY, INFINITY, INFINITY);
		++falling;
	}

	void decay(double delta) {
		if (!falling) return;
		for (Walker &w : walkers) {
			if (w.fall_left <= 0) continue;
			w.fall_left -= delta;
			if (w.airborne) {
				w.velocity.y -= real_t(18 * delta);
				Vector3 end = w.corpse + w.velocity * delta;
				auto ray = PhysicsRayQueryParameters3D::create(w.corpse + Vector3(0,.1,0), end);
				ray->set_collision_mask(clearance->get_collision_mask());
				Dictionary hit = world->get_direct_space_state()->intersect_ray(ray);
				if (!hit.is_empty()) {
					end = hit["position"];
					w.airborne = false;
				}
				w.corpse = end;
			}
			if (w.fall_left <= 0) --falling;
		}
	}

	bool rig(const PackedFloat32Array &frames, const Array &triangles, const PackedStringArray &names,
			const PackedInt32Array &organs, int count) {
		int n = triangles.size();
		if (n < 1 || n != names.size() || n != organs.size() || count < 1 ||
				frames.size() != int64_t(n) * 4 * (count + 1) * 12) return false;
		surfaces.clear();
		for (int i = 0; i < n; ++i) {
			PackedVector3Array faces = triangles[i];
			if (faces.is_empty() || organs[i] >= 24) return false;
			Surface s;
			s.box.position = faces[0];
			Vector3 *vertices = faces.ptrw();
			for (int j = 0; j < faces.size(); ++j) {
				s.box.expand_to(vertices[j]);
				vertices[j] *= 1024;
			}
			s.triangles.instantiate();
			if (!s.triangles->create_from_faces(faces)) return false;
			surfaces.push_back(s);
		}
		samples = count;
		poses = frames;
		part_names = names;
		part_organs = organs;
		fall_time = .42;
		return true;
	}

	Vector2 clip(int i) const {
		const Walker &w = walkers[i];
		if (w.fall_left > 0) return Vector2(MAX(0., 1 - w.fall_left / fall_time), 1);
		if (w.windup > 0 || w.strike_left > 0)
			return Vector2(CLAMP((w.windup > 0 ? .21 - w.windup : .46 - w.strike_left) / .46, 0., 1.), 2);
		if (!w.moving) return Vector2(std::fmod(w.phase / (Math_TAU * 13.), 1.), 3);
		const double cycle = (w.stride - .27) / 10.;
		return Vector2(cycle - std::floor(cycle), 0);
	}

	Transform3D root_pose(int i) const {
		const Walker &w = walkers[i];
		Vector3 at = w.detailed ? w.corpse : points[i];
		Vector3 angles(w.tilt.x, w.yaw, w.tilt.y);
		if (w.flinch > 0) {
			const real_t weight = w.flinch / .16f;
			angles.z += w.recoil.x * weight * .11f;
			at += Basis(Vector3(0,1,0), w.yaw).xform(w.recoil) * (weight * .062f);
		}
		return Transform3D(Basis::from_euler(angles), at);
	}

	// Contact and rendering interpolate the same two R2 samples.
	Transform3D local_pose(Vector2 sample, int part) const {
		real_t frame = sample.x * samples;
		int f = MIN(int(frame), samples - 1);
		const float *base = poses.ptr() + ((int(sample.y) * surfaces.size() + part) * 3 * (samples + 1) + f) * 4;
		Transform3D local;
		for (int r = 0; r < 3; ++r) {
			const float *v = base + r * (samples + 1) * 4;
			for (int c = 0; c < 3; ++c) local.basis[r][c] = Math::lerp(v[c], v[c+4], frame - f);
			local.origin[r] = Math::lerp(v[3], v[7], frame - f);
		}
		return local;
	}

	Transform3D part_pose(int slot, int part) const {
		return root_pose(slot) * local_pose(clip(slot), part);
	}

	Dictionary trace(Vector3 from, Vector3 to) const {
		Dictionary closest;
		if (!indexed || surfaces.empty() || !from.is_finite() || !to.is_finite()) return closest;
		const auto slots = candidates(from, to, 4.f, false);
		for (int j = 0; j < slots.size(); ++j) {
			const int i = slots[j];
			for (int part = 0; part < int(surfaces.size()); ++part) {
				int organ = part_organs[part];
				if (organ >= 0 && (walkers[i].missing & (1ULL << organ))) continue;
				const Surface &s = surfaces[part];
				Transform3D pose = part_pose(i, part);
				if (!pose.xform(s.box).intersects_segment(from, to)) continue;
				Transform3D inv = pose.affine_inverse();
				Dictionary hit = s.triangles->intersect_segment(inv.xform(from) * 1024, inv.xform(to) * 1024);
				if (hit.is_empty()) continue;
				Vector3 point = pose.xform(Vector3(hit["position"]) / 1024);
				if (from.distance_squared_to(point) > from.distance_squared_to(to)) continue;
				Vector3 normal = inv.basis.transposed().xform(Vector3(hit["normal"])).normalized();
				if (normal.dot(to - from) > 0) normal = -normal;
				closest["swarm_id"] = ids[i];
				closest["part"] = part;
				closest["organ"] = organ;
				closest["position"] = point;
				closest["normal"] = normal;
				closest["face_index"] = hit["face_index"];
				closest["collider"] = Variant();
				to = point;
			}
		}
		return closest;
	}

	// Identical direct priority for all rippers. Rocket footprints count
	// neighbours beyond sensor range, but never behind the firing boundary.
	PackedInt64Array rank(Vector3 pivot, double reach, double radius, double front,
			int minimum, double penalty, const PackedVector3Array &impacts) const {
		struct Target { int i; double density, distance; };
		std::vector<Target> list;
		visit(pivot, pivot, reach, [&](int i) {
			Vector3 p = points[i] + Vector3(0,.64,0);
			double distance = pivot.distance_squared_to(p);
			if (distance > reach * reach) return;
			double density = 0;
			if (radius > 0) {
				if (p.z < front) return;
				visit(p, p, radius, [&](int j) {
					if (points[j].z >= front && points[j].distance_squared_to(points[i]) < radius * radius) ++density;
				});
				if (density < minimum) return;
				Vector3 d = p - pivot;
				double time = CLAMP(1.08 + Vector2(d.x, d.z).length() * .019, 1.36, 3.65);
				Vector3 predicted = p + walkers[i].velocity * (.75 * time);
				predicted.z = MAX(predicted.z, front);
				for (int j = 0; j < impacts.size(); ++j) {
					Vector3 gap = predicted - impacts[j];
					gap.y = 0;
					if (gap.length_squared() < radius * radius) density -= penalty;
				}
			}
			list.push_back({i,density,distance});
		});
		std::sort(list.begin(), list.end(), [](const Target &a, const Target &b) {
			if (a.density != b.density) return a.density > b.density;
			return a.distance != b.distance ? a.distance < b.distance : a.i < b.i;
		});
		PackedInt64Array result;
		result.resize(list.size());
		for (int i = 0; i < int(list.size()); ++i) result[i] = ids[list[i].i];
		return result;
	}

	PackedVector3Array footsteps(Vector3 ear, double radius, int limit) const {
		std::vector<std::pair<real_t, int>> nearby;
		visit(ear, ear, radius, [&](int i) {
			if (walkers[i].airborne || !walkers[i].moving) return;
			real_t distance = ear.distance_squared_to(points[i]);
			if (distance < radius * radius) nearby.emplace_back(distance, i);
		});
		int n = MIN(limit, int(nearby.size()));
		std::partial_sort(nearby.begin(), nearby.begin() + n, nearby.end());
		PackedVector3Array result;
		for (int j = 0; j < n; ++j) {
			int i = nearby[j].second;
			const Walker &w = walkers[i];
			if (!w.contact) continue;
			result.push_back(points[i]);
			result.push_back(Vector3(i, w.velocity.length(), 0));
		}
		return result;
	}

	PackedInt32Array population() const {
		int live = 0, wounded = 0, inside = 0;
		for (const Walker &w : walkers) {
			if (w.detailed) continue;
			++live;
			if (w.hp < w.max_hp) ++wounded;
			if (w.inside) ++inside;
		}
		PackedInt32Array counts;
		counts.push_back(live);
		counts.push_back(wounded);
		counts.push_back(inside);
		return counts;
	}

	Array artillery(double min_z, double max_z) const {
		PackedVector3Array contacts, velocities;
		for (int i = 0; i < ids.size(); ++i) {
			if (!ids[i] || points[i].z <= min_z || points[i].z > max_z) continue;
			contacts.push_back(points[i] + Vector3(0,.64,0));
			velocities.push_back(walkers[i].velocity);
		}
		Array result;
		result.push_back(contacts);
		result.push_back(velocities);
		return result;
	}

	// Resolve the entire blast against this step's index. Scene effects
	// run afterwards and cannot invalidate the remaining candidates.
	Array area_hits(Vector3 point, Vector3 normal, double amount, double radius, double penetration, bool blast, int mask) {
		PackedVector3Array impacts;
		PackedInt64Array deaths;
		auto *space = world.is_valid() ? world->get_direct_space_state() : nullptr;
		if (space && indexed && amount > 0 && radius > 0 && std::isfinite(radius) && point.is_finite()) {
			auto ray = PhysicsRayQueryParameters3D::create(point + normal * .08f, point);
			ray->set_collision_mask(mask);
			const auto slots = candidates(point, point, radius, true);
			for (int j = 0; j < slots.size(); ++j) {
				int i = slots[j];
				int64_t id = ids[i];
				Vector3 center = points[i] + Vector3(0,.64,0);
				double distance = point.distance_to(center);
				if (distance >= radius) continue;
				if (!blast) {
					ray->set_to(center);
					if (!space->intersect_ray(ray).is_empty()) continue;
				}
				double power = amount * Math::lerp(1., blast ? .42 : .36, distance / radius);
				Vector3 direction = (blast ? center - point : point - center).normalized();
				int result = damage_hit(id, -1, power, center, direction, penetration, true);
				if (!result) continue;
				impacts.push_back(center);
				deaths.push_back(result & 4 ? id : 0);
			}
		}
		Array result;
		result.push_back(impacts);
		result.push_back(deaths);
		return result;
	}
