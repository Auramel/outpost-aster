// Included in AsterSwarmMarch. The scene keeps generation-tagged handles only.
// The steering grid deliberately lags motion; rounds need a fresh index.
	struct Surface {
		Ref<TriangleMesh> triangles;
		AABB box;
	};
	struct Rig {
		std::vector<Surface> surfaces;
		PackedStringArray part_names;
		PackedInt32Array part_organs;
		PackedFloat32Array poses;
		std::vector<int> streams, distant;
		std::vector<uint64_t> masks;
		real_t period = 0, reach = 0;
		int rock = -1, socket = -1;
		bool articulated = false, passenger = false;
		PackedInt32Array hinges, eggs;
		PackedVector3Array mounts;
		std::vector<Transform3D> meshes;
		uint64_t right_wing = 0;
		Ref<MultiMesh> warning;
		std::vector<Vector3> toes;
		std::vector<real_t> step_offset;
	};
	Rig rigs[KIND_COUNT];
#include "swarm_wings.h"
	const Rig &rig_for(int i) const { return rigs[walkers[i].kind]; }
	real_t trace_radius = 4.f;
	int samples = 0;
	uint32_t generation = 0;
	// Contacts refresh every step. Reuse dense bucket heads and retain
	// the full grid coordinates in each link for wrapped maps.
	struct ContactLink { int x, z, next; };
	mutable std::vector<int> buckets;
	mutable std::vector<ContactLink> links;
	mutable bool indexed = false;

	static void bind_combat() {
		ClassDB::bind_method(D_METHOD("artillery", "min_z", "max_z"), &AsterSwarmMarch::artillery);
		ClassDB::bind_method(D_METHOD("artillery_counts", "predicted", "weights", "radius_squared"), &AsterSwarmMarch::artillery_counts);
		ClassDB::bind_method(D_METHOD("area_hits", "point", "normal", "amount", "radius", "penetration", "blast", "mask", "mine", "fragments", "direct"), &AsterSwarmMarch::area_hits, DEFVAL(false), DEFVAL(false), DEFVAL(0));
		ClassDB::bind_method(D_METHOD("rig", "poses", "triangles", "names", "organs", "samples"), &AsterSwarmMarch::rig);
		ClassDB::bind_method(D_METHOD("reindex"), &AsterSwarmMarch::reindex);
		ClassDB::bind_method(D_METHOD("decay", "delta"), &AsterSwarmMarch::decay);
		ClassDB::bind_method(D_METHOD("trace", "from", "to", "ignore"), &AsterSwarmMarch::trace, DEFVAL(0));
		ClassDB::bind_method(D_METHOD("species_rig", "kind", "frames", "trees", "boxes", "names", "organs", "count", "period", "sockets", "wings"), &AsterSwarmMarch::species_rig, DEFVAL(Dictionary()));
		ClassDB::bind_method(D_METHOD("part_transform", "id", "part"), &AsterSwarmMarch::part_transform);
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

	static uint32_t contact_bucket(int x, int z) {
		return ((uint32_t(x) & 127) << 7) | (uint32_t(z) & 127);
	}

	void index_contact(int i) const {
		const Vector3 &p = points[i];
		const int x = cell_at(p.x), z = cell_at(p.z);
		int &head = buckets[contact_bucket(x,z)];
		links[i] = {x, z, head};
		head = i;
	}

	// A round can arrive after an admission, seat change or placement and
	// before the next simulation step. Never advance poses or consume a
	// footstep just to refresh this derived spatial cache.
	void ensure_contacts() const {
		if (indexed) return;
		buckets.assign(128 * 128, -1);
		links.resize(walkers.size());
		for (int i = int(walkers.size()) - 1; i >= 0; --i)
			if (ids[i]) index_contact(i);
		indexed = true;
	}

	void reindex() {
		buckets.assign(128 * 128, -1);
		links.resize(walkers.size());
		for (int i = int(walkers.size()) - 1; i >= 0; --i) {
			if (!ids[i]) continue;
			Walker &w = walkers[i];
			int half = int(w.stride * 2);
			w.contact = half != w.half_stride;
			w.half_stride = half;
			double cadence = w.moving ? 15.2 : 4.2;
			if (w.kind == K_SHOOTER && w.moving && w.rate > 1 && w.base_speed > 0 &&
					size_t(i) < routes.size() && routes[i].stage == INCOMING) {
				const real_t speed = Vector2(w.velocity.x, w.velocity.z).length();
				cadence *= MAX(1.f, speed / w.base_speed);
			}
			if (air_kind(w.kind)) {
				if (i >= int(wing_poses.size()) || wing_poses[i].generation != ids[i]) wing_step(i, 0.);
			} else {
				w.phase += (carried(i) ? 4.2 : cadence) / 60.;
				if (mixed && !rig_for(i).articulated && rig_for(i).period > 0) {
					const Vector2 next = clip(i);
					if (rig_for(i).passenger && next.y >= 4) {
						// No walking offset on a passenger. Its pose is relative to the carrier.
						w.blend_tick = -10;
					} else if (w.last_clip.y >= 0 && w.last_clip.y != next.y) {
						w.blend_from = w.last_clip;
						w.blend_tick = tick;
					}
					w.last_clip = next;
				}
			}
			index_contact(i);
		}
		indexed = true;
	}

	template<class F>
	void visit(Vector3 a, Vector3 b, real_t radius, F accept) const {
		ensure_contacts();
		if (walkers.empty()) return;
		const int64_t *active = ids.ptr();
		int x0 = cell_at(MIN(a.x,b.x) - radius), x1 = cell_at(MAX(a.x,b.x) + radius);
		int z0 = cell_at(MIN(a.z,b.z) - radius), z1 = cell_at(MAX(a.z,b.z) + radius);
		for (int x = x0; x <= x1; ++x) {
			for (int z = z0; z <= z1; ++z) {
				for (int i = buckets[contact_bucket(x,z)]; i >= 0; i = links[i].next)
					if (links[i].x == x && links[i].z == z && active[i]) accept(i);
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
		const bool flyer = air_kind(w.kind);
		if (off_ground(i)) w.airborne = true;
		if (air_enabled && (flyer || flights[i].carrier)) unlink_flight(i, true);
		if (flyer) w.velocity.y = MIN(0.f, w.velocity.y);
		w.hp = 0;
		w.corpse = points[i];
		if (!flyer && rig_for(i).articulated) w.phase = w.action_phase;
		else if (!flyer && mixed && rig_for(i).period > 0 && !w.airborne) {
			w.blend_from = clip(i);
			w.blend_tick = tick;
		}
		w.action = 0;
		w.kick = 0;
		w.fall_left = flyer ? profiles[w.kind].duration : w.airborne ? 1.2 : fall_time;
		w.detailed = true;
		retire(i);
		++falling;
	}

	void decay(double delta) {
		if (!falling) return;
		for (Walker &w : walkers) {
			if (w.fall_left <= 0) continue;
			w.fall_left -= delta;
			if (w.airborne && w.kind != K_KAMIKAZE && world.is_valid()) {
				if (air_kind(w.kind) && w.kind != K_THUNDERWING) {
					const real_t drag = MAX(0., 1. - delta * 1.5);
					w.velocity.x *= drag;
					w.velocity.z *= drag;
				}
				w.velocity.y -= real_t((air_kind(w.kind) ? 23 : 18) * delta);
				const int i = int(&w - walkers.data());
				if (air_kind(w.kind) || falling_passenger(i)) {
					fall_air_body(world->get_direct_space_state(), i, delta);
				} else {
					Vector3 end = w.corpse + w.velocity * delta;
					auto ray = PhysicsRayQueryParameters3D::create(w.corpse + Vector3(0,.1,0), end);
					ray->set_collision_mask(clearance->get_collision_mask());
					Dictionary hit = world->get_direct_space_state()->intersect_ray(ray);
					if (!hit.is_empty()) {
						end = hit["position"];
						w.airborne = false;
						w.velocity = Vector3();
					}
					w.corpse = end;
				}
			}
			if (air_kind(w.kind)) wing_fall(int(&w - walkers.data()), delta);
			if (w.fall_left <= 0) species_fall_finished(int(&w - walkers.data()));
		}
	}

	bool rig(const PackedFloat32Array &frames, const Array &triangles, const PackedStringArray &names,
			const PackedInt32Array &organs, int count) {
		int n = triangles.size();
		if (n < 1 || n != names.size() || n != organs.size() || count < 1 ||
				frames.size() != int64_t(n) * 4 * (count + 1) * 12) return false;
		Rig r;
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
			r.surfaces.push_back(s);
		}
		samples = count;
		r.poses = frames;
		r.part_names = names;
		r.part_organs = organs;
		measure_rig(r);
		rigs[0] = std::move(r);
		fall_time = .42;
		return true;
	}

	// Bound the entire animation in root space, including inclines and recoil.
	// Each in-between vertex lies on a segment joining two sampled vertices.
	void measure_rig(Rig &r) {
		const int parts = int(r.surfaces.size());
		const int frames = samples + 1;
		const int tracks = r.poses.size() / (parts * frames * 12);
		const float *base = r.poses.ptr();
		for (int j = 0; j < parts; ++j) {
			int organ = r.part_organs[j];
			r.masks.push_back(organ >= 0 ? 1ULL << organ : 0);
			for (int track = 0; track < tracks; ++track) {
				const float *first = base + (track * parts + j) * frames * 12;
				for (int f = 0; f < frames; ++f) {
					Transform3D pose;
					for (int row = 0; row < 3; ++row) {
						const float *v = first + (row * frames + f) * 4;
						pose.basis[row] = Vector3(v[0], v[1], v[2]);
						pose.origin[row] = v[3];
					}
					const AABB bounds = pose.xform(r.surfaces[j].box);
					const Vector3 extent = bounds.position.abs().max(bounds.get_end().abs());
					r.reach = MAX(r.reach, extent.length_squared());
				}
			}
		}
		r.reach = std::sqrt(r.reach) + .1f;
		trace_radius = MAX(trace_radius, r.reach);
	}

	// Templates already own the HQ-14 acceleration structures. Share them,
	// including identical left/right meshes, after the detached template dies.
	bool species_rig(int kind, const PackedFloat32Array &frames, const Array &trees, const Array &boxes,
			const PackedStringArray &names, const PackedInt32Array &organs, int count, double period,
			const PackedInt32Array &sockets, const Dictionary &wings) {
		const int n = trees.size();
		if (kind < 0 || kind >= KIND_COUNT || n < 1 || n != boxes.size() || n != names.size() || n != organs.size() ||
				count < 1 || (samples && samples != count) || sockets.size() != 4 || !(period > 0)) return false;
		const bool glb = kind == K_REAPER || kind == K_STAR || kind == K_THUNDERWING;
		int tracks = 1;
		switch (kind) {
			case K_RIPPER: tracks = species_counts[K_TRANSPORTER] ? 6 : 4; break;
			case K_FLYER: case K_KAMIKAZE: case K_TRANSPORTER: tracks = 0; break;
			case K_SHOOTER: tracks = 5; break;
			case K_CATAPULT: tracks = 6; break;
			case K_RAM: case K_TANK: tracks = 7; break;
			case K_CRUSHER: tracks = 11; break;
			default: if (!glb) return false;
		}
		if (frames.size() != int64_t(n) * tracks * (count + 1) * 12) return false;
		Rig r;
		r.period = period;
		r.articulated = glb;
		r.passenger = kind == K_RIPPER && tracks == 6;
		r.poses = frames;
		r.part_names = names;
		r.part_organs = organs;
		for (int j = 0; j < n; ++j) {
			Surface s;
			s.triangles = trees[j];
			s.box = boxes[j];
			if (s.triangles.is_null() || organs[j] >= 63) return false;
			r.surfaces.push_back(s);
		}
		for (int j = 0; j < sockets.size(); ++j)
			if (sockets[j] < -1 || sockets[j] >= n) return false;
		r.socket = sockets[0];
		r.rock = sockets[1];
		samples = count;
		fall_time = .42;
		measure_rig(r);
		if (air_kind(kind) && !rig_wings(r, kind, wings)) return false;
		if (glb && !air_kind(kind)) {
			// A leg is one rigid blade. Find its actual tip on the imported contact
			// surface once, before the mirrored joint scale is applied.
			const PackedStringArray keys = species_data[kind].get("keys", PackedStringArray());
			r.toes.resize(n);
			r.step_offset.resize(n);
			for (int j = 0; j < n; ++j) {
				if (organs[j] < 0 || organs[j] >= keys.size()) continue;
				const String key = keys[organs[j]];
				const bool mid = key.begins_with("Mid");
				if (!mid && !key.begins_with("Fore") && !key.begins_with("Hind")) continue;
				const PackedVector3Array vertices = r.surfaces[j].triangles->get_faces();
				Vector3 tip;
				for (int v = 0; v < vertices.size(); ++v)
					if (vertices[v].y < tip.y) tip = vertices[v];
				r.toes[j] = tip / 1024.f;
				r.step_offset[j] = (mid != key.ends_with("R") ? .5f : 0.f) + (mid ? .02f : 0.f);
				const auto &box = r.surfaces[j].box;
				const real_t length = box.position.abs().max(box.get_end().abs()).length();
				// Full swept radius of the blade, including the moving hip.
				const float *base = r.poses.ptr() + j * (count + 1) * 12;
				for (int f = 0; f <= count; ++f) {
					const float *row = base + 4*f + 3;
					const Vector3 hip(row[0], row[4*(count+1)], row[8*(count+1)]);
					r.reach = MAX(r.reach, hip.length() + length + .1f);
				}
			}
		}
		// A seated passenger rotates about the carrier. Bound the maximum
		// separation from its physical target point as the carrier pitches.
		if (r.passenger) r.reach += Vector3(0,1.43f,.05f).length() + Vector3(0,1.217f,.451f).length() + .064f;
		trace_radius = MAX(trace_radius, r.reach);
		// Inherited visibility of a mounted core or rock. Damage still goes
		// to the actual organ intersected by the projectile.
		for (int j = 0; j < 2; ++j)
			if (sockets[j] >= 0 && sockets[j+2] >= 0) r.masks[sockets[j]] |= r.masks[sockets[j+2]];
		rigs[kind] = std::move(r);
		return true;
	}

	bool part_visible(int i, int part) const {
		const Walker &w = walkers[i];
		const Rig &r = rig_for(i);
		if (w.buried || (w.missing & r.masks[part]) || (w.detailed && w.kind == K_KAMIKAZE)) return false;
		if (part != r.rock) return true;
		return !w.detailed && (w.action == LIFT_ROCK || w.action == THROW_ROCK || (w.action == DIG_ROCK && w.action_phase >= .42));
	}

	static double loop_phase(double t) { return t - std::floor(t); }

	// The first four channels keep the march atlas layout. Special channels
	// are local to the species. Full GLBs use their own authored time axis.
	Vector2 clip(int i) const {
		const Walker &w = walkers[i];
		const Rig &r = rig_for(i);
		if (w.kind == K_THUNDERWING) {
			const double t = i < int(wing_poses.size()) ? wing_poses[i].seconds : 0.;
			return Vector2(loop_phase(t / r.period), 0);
		}
		if (!r.meshes.empty()) return Vector2();
		if (r.passenger && !w.detailed && off_ground(i))
			return Vector2(loop_phase(w.phase / (Math_TAU * 13.)), carried(i) ? 4 : 5);
		if (r.articulated) {
			const double seconds = w.detailed ? w.phase : w.action_phase;
			return Vector2(CLAMP(seconds / r.period, 0., 1.), 0);
		}
		if (w.fall_left > 0) return Vector2(MAX(0., 1 - w.fall_left / fall_time), 1);
		const bool melee = w.windup > 0 || w.strike_left > 0;
		const double strike = CLAMP((w.windup > 0 ? .21 - w.windup : .46 - w.strike_left) / .46, 0., 1.);
		const double progress = CLAMP(w.action_phase, 0., 1.);
		// Use distance for the planted stride, including charges and rage.
		const double cycle = loop_phase(w.kind == K_RIPPER ? (w.stride - .27) / 10. :
				w.stride * 1.36 / (w.base_speed * r.period));
		const double idle = w.moving ? 0. : loop_phase(w.phase / (Math_TAU * 13.));
		if (w.kind == K_CRUSHER && w.kick > 0 && w.action != LIFT_ROCK)
			return Vector2(1.f - w.kick / .25f, w.action == RAGE ? 10 : 7);
		switch (w.action) {
			case LIFT_ROCK: return Vector2(progress, roles[i].enraged ? 9 : 4);
			case AIM_NEEDLE: case DIG_RAM: case DIG_ROCK: return Vector2(progress, 4);
			case BRACE_RAM: case THROW_ROCK: return Vector2(progress, 5);
			case CHARGE_RAM: return Vector2(cycle, 6);
			case SHIELD: case RAGE:
				if (melee) return Vector2(strike, 6);
				return w.moving ? Vector2(cycle, w.action == RAGE ? 8 : 4) : Vector2(idle, 5);
		}
		if (melee) return Vector2(strike, 2);
		if (!w.moving) return Vector2(idle, 3);
		return Vector2(cycle, 0);
	}

	Transform3D root_pose(int i) const {
		const Walker &w = walkers[i];
		if (air_kind(w.kind)) return wing_root(i);
		if (w.kind == K_RIPPER && !w.detailed && carried(i)) {
			const int carrier = resolve(flights[i].carrier);
			if (carrier >= 0) {
				const Basis seat = Basis(Vector3(1,0,0), .442f).rotated(Vector3(0,0,1), .004f * std::sin(w.phase));
				return wing_root(carrier) * Transform3D(seat, Vector3(0,-1.217f,-.451f));
			}
		}
		Vector3 at = w.detailed ? w.corpse : points[i];
		Vector3 angles(w.tilt.x, w.yaw, w.tilt.y);
		if (rig_for(i).articulated) {
			if (w.detailed) {
				const real_t fall = Math::smoothstep(0.f, .36f, real_t(fall_time - w.fall_left));
				const real_t side = w.recoil.x < 0.f ? -1.f : 1.f;
				angles.z += side * fall * (w.kind == K_REAPER ? .84f : .52f);
				angles.x -= .17f * fall;
				at.y -= fall * (w.kind == K_REAPER ? .38f : .20f);
			} else {
				// The Reaper GLB already transfers the weight into its sickle.
				if (w.kind != K_REAPER) {
					const real_t t = w.windup > 0 ? .21f - w.windup : .46f - w.strike_left;
					angles.x += .09f * Math::smoothstep(0.f,.10f,t) - .21f * Math::smoothstep(.10f,.21f,t)
							+ .12f * Math::smoothstep(.21f,.46f,t);
				}
				angles.z += .045 * std::sin(tick * (65. / 60.)) * w.flinch / .16;
			}
		} else if (w.flinch > 0 && (!w.detailed || !w.kind)) {
			const real_t weight = w.flinch / .16f;
			angles.z += w.kind ? std::sin(w.phase) * weight * .065f : w.recoil.x * weight * .11f;
			at += Basis(Vector3(0,1,0), w.yaw).xform(w.kind ? Vector3(0,0,.06f) : w.recoil * .062f) * weight;
		}
		if (w.kind == K_SHOOTER && !w.detailed) angles.x += w.kick * .31f;
		return Transform3D(Basis::from_euler(angles), at);
	}

	// The phase and atlas stride are shared by all parts in this clip.
	// Keep the atlas pointer local to the current native call.
	struct PoseFrame {
		const float *base = nullptr;
		size_t stride = 0;
		real_t weight = 0;

		Transform3D sample(int part) const {
			Transform3D local;
			for (int row = 0; row < 3; ++row) {
				const float *v = base + (size_t(part)*3 + row) * stride;
				for (int c = 0; c < 3; ++c) local.basis[row][c] = Math::lerp(v[c], v[c+4], weight);
				local.origin[row] = Math::lerp(v[3], v[7], weight);
			}
			return local;
		}
	};

	PoseFrame pose_frame(const Rig &r, Vector2 sample) const {
		const real_t frame = CLAMP(sample.x, 0.f, 1.f) * samples;
		const int f = MIN(int(frame), samples - 1);
		const size_t stride = size_t(samples + 1) * 4;
		return {r.poses.ptr() + int(sample.y) * r.surfaces.size() * 3 * stride + f*4, stride, frame-f};
	}

	Transform3D sample_pose(const Rig &r, Vector2 sample, int part) const {
		return pose_frame(r,sample).sample(part);
	}

	// Grounded Anubis rigs play a combat clip independently of their travel.
	// Keep alternating feet in stance while the fan, barrel or sickles animate.
	void plant_blade(const Walker &w, const Rig &r, int part, Transform3D &local) const {
		const real_t period = 2.f * step_profiles[w.kind].spacing;
		if (period <= 0.f) return;
		const real_t t = loop_phase(w.stride * 1.36 / period + r.step_offset[part]);
		const real_t stance = w.kind == K_STAR ? .63f : .55f;
		const real_t u = MAX(0.f, (t - stance) / (1.f - stance));
		const real_t arc = 4.f * u * (1.f - u);
		const real_t swing = u * u * (3.f - 2.f * u);
		const Vector3 tip = local.basis.xform(r.toes[part]);
		const real_t lift = (w.kind == K_REAPER ? .23f : .16f) * arc * arc;
		const real_t y = Math::lerp(tip.y, lift - local.origin.y, w.walk_weight);
		const real_t radius = std::sqrt(MAX(.0001f, tip.length_squared() - y*y));
		const real_t travel = period * (t - .5f * stance - swing);
		const real_t z = CLAMP(tip.z + travel * w.walk_weight, -.94f*radius, .94f*radius);
		const real_t x = std::copysign(std::sqrt(radius*radius - z*z), tip.x);
		const Quaternion rotation(tip.normalized(), Vector3(x,y,z).normalized());
		local.basis = Basis(rotation) * local.basis;
	}

	// The crusher is wider than its shell by almost a body width. Adduct
	// the forelegs and sweep the hindlegs back as it enters the stairwell.
	// Use a rigid rotation about each socket, preserving the vertical footfall
	// in the local ground plane. The hammer first follows the foreleg pivot.
	real_t stair_fold(int i) const {
		const Walker &w = walkers[i];
		if (w.kind != K_CRUSHER || outer_gate < 0 || inner_gate < 0 || layout.size() <= 9) return 0;
		const Vector3 at = w.detailed ? w.corpse : points[i];
		const real_t lead = at.z - sections[outer_gate].at.z;
		if (lead > 18.f || at.z < layout[9].z - 10.f || std::abs(at.x) > 8.f) return 0;
		if (i >= int(routes.size()) || routes[i].generation != ids[i]) return 0;
		const int wall = routes[i].wall;
		if (wall != outer_gate && wall != inner_gate) return 0;
		return (1.f - Math::smoothstep(12.f,18.f,lead)) *
				(1.f - Math::smoothstep(3.f,7.f, std::abs(at.x))) *
				Math::smoothstep(-10.f,-6.f,at.z - layout[9].z);
	}

	static Basis sweep_limb(const Transform3D &limb, real_t side, real_t target, real_t fold) {
		const Vector3 x = limb.basis.get_column(0);
		const real_t yaw = std::atan2(-x.z, side*x.x);
		return Basis(Vector3(0,1,0),side*fold*(target-yaw));
	}

	// A single terrain normal cannot describe the foot of the ramp. Rotate
	// each chain around its shoulder until the supporting tip clears both
	// planes. Use distances from the running clip in the crab's own frame.
	Basis stair_pitch(int i, int joint, Vector3 socket, real_t fold) const {
		const Vector3 at = points[i];
		const real_t toe = sections[inner_gate].at.z - .40f;
		if (walkers[i].detailed || at.z > toe + 7.5f || at.z < toe - 6.f || toe <= layout[9].z) return Basis();
		const real_t slope = layout[9].y / (toe - layout[9].z);
		const real_t span = (joint < 2 ? 6.8f : joint == 2 ? 3.55f : -4.92f) + socket.z;
		const real_t pitch = walkers[i].tilt.x;
		// In the vertical plane positive distance is towards the courtyard.
		const Vector2 origin = Vector2(-socket.z, socket.y).rotated(pitch) + Vector2(toe-at.z,at.y);
		const Vector2 ray = Vector2(span,-socket.y);
		real_t correction = 0.f;
		for (int k = 0; k < 2; ++k) {
			const Vector2 leg = ray.rotated(pitch + correction);
			const Vector2 p = origin + leg;
			const real_t normal = p.x > 0 ? slope : 0.f;
			const real_t penetration = p.x * normal - p.y;
			const real_t tangent = leg.x + normal * leg.y;
			if (penetration < .005f || std::abs(tangent) < .5f) break;
			correction += CLAMP(penetration/tangent,-.47f,.47f);
		}
		return Basis(Vector3(1,0,0),fold * CLAMP(correction,-.72f,.88f));
	}

	void tuck_limb(int i, Vector2 sample, int part, Transform3D &local) const {
		const real_t fold = stair_fold(i);
		if (!fold) return;
		// Ordered by special_bug: paired shoulders, wrists, middle and rear legs.
		const int joint = (part-3) % 4;
		const real_t side = part < 7 ? -1.f : 1.f;
		constexpr real_t angle[] = {.786f,.327f,1.64f,-1.116f};
		Vector3 pivot = local.origin;
		if (joint == 1) {
			const auto arm = body_clip(i,sample,part-1);
			pivot = arm.origin;
			local.origin = arm.origin + sweep_limb(arm,side,angle[0],fold).xform(local.origin-arm.origin);
		}
		const Basis lift = stair_pitch(i,joint,pivot,fold);
		local.origin = pivot + lift.xform(local.origin-pivot);
		// Turn the long heads towards the centre while they clear the
		// bottom step. At full lift the outer edge otherwise clips the rail.
		const real_t toe_in = joint == 1 ? .085f * Math::smoothstep(.04f,.42f,lift[2][1]) : 0.f;
		local.basis = lift * sweep_limb(local,side,angle[joint]+toe_in,fold) * local.basis;
	}

	Transform3D body_clip(int i, Vector2 sample, int part) const {
		const Rig &r = rig_for(i);
		const Walker &w = walkers[i];
		Transform3D local = sample_pose(r, sample, part);
		if (!r.toes.empty() && r.toes[part].y < 0 && w.walk_weight > 0)
			plant_blade(w, r, part, local);
		// The scoop and its stone follow the same transition as the tail.
		if (tick - w.blend_tick < 6 && (w.kind == K_CATAPULT || (part != r.rock && part != r.socket))) {
			const real_t elapsed = w.detailed ? (fall_time - w.fall_left) * 60. : tick - w.blend_tick;
			const real_t blend = Math::smoothstep(0.f, 6.f, elapsed);
			const Transform3D from = sample_pose(r, w.blend_from, part);
			local = from.interpolate_with(local, blend);
		}
		return local;
	}

	// A single pose serves rendering, release sockets, wound decals and traces.
	Transform3D local_pose(int i, Vector2 sample, int part) const {
		const Rig &r = rig_for(i);
		if (!r.meshes.empty()) {
			if (i < int(wing_poses.size()) && (!ids[i] || wing_poses[i].generation == ids[i]))
				return wing_poses[i].joints[r.hinges[part]] * r.meshes[part];
			return Transform3D(Basis(), r.mounts[r.hinges[part]]) * r.meshes[part];
		}
		const Walker &w = walkers[i];
		Transform3D local = body_clip(i,sample,part);
		if (w.kind == K_CRUSHER && part >= 3 && part <= 10) tuck_limb(i,sample,part,local);
		if (part == r.socket && walkers[i].kind == K_SHOOTER && walkers[i].kick > 0 && !walkers[i].detailed)
			local.basis *= Basis(Vector3(1,0,0), walkers[i].kick * .72f);
		return local;
	}

	Transform3D part_pose(int slot, int part) const {
		return root_pose(slot) * local_pose(slot, clip(slot), part);
	}

	Transform3D part_transform(int64_t id, int part) const {
		const int i = resolve(id);
		if (i < 0 || part < 0 || part >= int(rig_for(i).surfaces.size()) || !part_visible(i, part))
			return Transform3D(Basis(), Vector3(INFINITY, INFINITY, INFINITY));
		return part_pose(i, part);
	}

	Vector3 role_socket(int i, int left = 0) const {
		if (walkers[i].kind == K_FLYER) return needle_socket(i);
		if (walkers[i].kind == K_THUNDERWING) return egg_socket(i, flights[i].egg);
		const int part = rig_for(i).socket;
		if (part < 0) return Vector3(INFINITY, INFINITY, INFINITY);
		const Transform3D pose = part_pose(i, part);
		switch (walkers[i].kind) {
			case K_CATAPULT: return pose.xform(Vector3(0,.19f,.18f));
			case K_SHOOTER: return pose.xform(Vector3(left % 2 ? -.10f : .10f,0,0));
			default: return pose.origin;
		}
	}

	Dictionary trace(Vector3 from, Vector3 to, int64_t ignore = 0) const {
		Dictionary closest;
		if (!samples || !from.is_finite() || !to.is_finite()) return closest;
		const auto slots = candidates(from, to, trace_radius, false);
		for (int j = 0; j < slots.size(); ++j) {
			const int i = slots[j];
			if (walkers[i].buried || ids[i] == ignore) continue;
			const Rig &r = rig_for(i);
			const Vector3 d = to - from, p = points[i] - from;
			const real_t t = d.length_squared() ? CLAMP(p.dot(d) / d.length_squared(), 0.f, 1.f) : 0;
			if ((p - d * t).length_squared() > r.reach * r.reach) continue;
			const Transform3D root = root_pose(i);
			const Vector2 animation = clip(i);
			for (int part = 0; part < int(r.surfaces.size()); ++part) {
				if (!part_visible(i, part) || (walkers[i].kind == K_CRUSHER && part == r.rock)) continue;
				const int organ = r.part_organs[part];
				const Surface &s = r.surfaces[part];
				Transform3D pose = root * local_pose(i, animation, part);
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

	// Same type order as AsterTurretTuning.Type.
	enum GunType { THRESHER, STINGER, DRAGONFLY, BULBA, DREADNOUGHT, BULBA_AIR };

	bool sensor_visible(int i) const {
		return !walkers[i].buried;
	}

	bool rocket_candidate(int i, double front) const {
		return !off_ground(i) && !walkers[i].buried && points[i].z >= front && (!mixed || !role_confined(i));
	}

	bool gun_candidate(int i, int gun, double front) const {
		if (!sensor_visible(i)) return false;
		if (gun == DRAGONFLY || gun == BULBA_AIR) return air_kind(walkers[i].kind);
		if (gun == BULBA) return rocket_candidate(i, front);
		// Passengers remain hittable, but neither air nor ground guns
		// acquire them until they land.
		return !off_ground(i) || (gun == THRESHER && air_kind(walkers[i].kind));
	}

	PackedVector3Array gun_track(int64_t id, int gun, double front) const {
		int i = resolve(id);
		return i >= 0 && gun_candidate(i, gun, front) ? aim(i) : PackedVector3Array();
	}

	double body_protection(int i) const {
		const auto &armor = anatomy[walkers[i].kind].armor;
		return armor.is_empty() ? 0. : armor[BODY];
	}

	double gun_priority(int i, int gun) const {
		const Walker &w = walkers[i];
		if (gun == BULBA_AIR) {
			if (w.kind == K_THUNDERWING) return 5.;
			if (w.kind == K_KAMIKAZE) return 4.;
			if (w.kind == K_TRANSPORTER) return has_load(i) ? 3. : 0.;
			return mixed && flights[i].mode == DIVE ? 2. : 1.;
		}
		if (gun == DRAGONFLY) {
			if (w.kind == K_KAMIKAZE) return 3.;
			if (w.kind == K_TRANSPORTER) return has_load(i) ? 2. : 0.;
			return 1.;
		}
		if (air_kind(w.kind)) return 0.;
		if (gun == STINGER) return body_protection(i);
		if (gun == BULBA) {
			if (w.kind != K_CATAPULT || w.tail_disabled) return 0.;
			return role_catapult_active(i) ? 2. : 1.;
		}
		if (w.kind == K_SHOOTER) return 4.;
		if (w.kind == K_RIPPER) return 3.;
		return anatomy[w.kind].heavy ? 1. : 2.;
	}

	PackedInt64Array rank(Vector3 pivot, double reach, double radius, double front,
			int minimum, double penalty, const PackedVector3Array &impacts) const {
		return rank_gun(pivot, reach, radius, front, minimum, penalty, impacts, radius > 0 ? BULBA : THRESHER);
	}

	PackedInt64Array rank_gun(Vector3 pivot, double reach, double radius, double front,
			int minimum, double penalty, const PackedVector3Array &impacts, int gun) const {
		if (mixed && (gun == DRAGONFLY || gun == BULBA_AIR) && !living[K_FLYER] &&
				!living[K_KAMIKAZE] && !living[K_TRANSPORTER] && !living[K_THUNDERWING]) {
			// A later role query can observe the index even on an empty scan.
			ensure_contacts();
			return PackedInt64Array();
		}
		const Vector3 *positions = walkers.empty() ? nullptr : points.ptr();
		const int impact_count = impacts.size();
		const Vector3 *incoming = impact_count ? impacts.ptr() : nullptr;
		struct Target { int i; double priority, density, distance; };
		std::vector<Target> list;
		visit(pivot, pivot, reach, [&](int i) {
			Vector3 p = hit_center(i);
			double distance = pivot.distance_squared_to(p);
			if (distance > reach * reach || !gun_candidate(i, gun, front)) return;
			double density = 0;
			double priority = gun_priority(i, gun);
			if (gun == BULBA) {
				if (!priority) {
					visit(p, p, radius, [&](int j) {
						if (positions[j].distance_squared_to(positions[i]) < radius * radius && rocket_candidate(j, front)) ++density;
					});
					if (density < minimum) return;
				}
				Vector3 d = p - pivot;
				double time = CLAMP(1.08 + Vector2(d.x, d.z).length() * .019, 1.36, 3.65);
				Vector3 predicted = p + walkers[i].velocity * (.75 * time);
				predicted.z = MAX(predicted.z, front);
				for (int j = 0; j < impact_count; ++j) {
					Vector3 gap = predicted - incoming[j];
					gap.y = 0;
					if (gap.length_squared() < radius * radius) density -= penalty;
				}
			}
			list.push_back({i,priority,density,distance});
		});
		std::sort(list.begin(), list.end(), [](const Target &a, const Target &b) {
			if (a.priority != b.priority) return a.priority > b.priority;
			if (a.density != b.density) return a.density > b.density;
			return a.distance != b.distance ? a.distance < b.distance : a.i < b.i;
		});
		PackedInt64Array result;
		result.resize(list.size());
		if (list.empty()) return result;
		int64_t *out = result.ptrw();
		const int64_t *active = ids.ptr();
		for (int i = 0; i < int(list.size()); ++i) out[i] = active[list[i].i];
		return result;
	}

	// The sound bank observes only the nearest moving bodies. Keep its
	// phase in the pool and invalidate on a skipped frame or slot reuse.
	struct StepProfile {
		real_t range = 0, spacing = 0, minimum = 0;
	};
	struct FootContact {
		int64_t generation = 0;
		int frame = -2;
		Vector3 last;
		real_t distance = 0;
	};
	StepProfile step_profiles[KIND_COUNT];
	std::vector<FootContact> foot_contacts;

	void setup_steps() {
		foot_contacts.clear();
		for (int k = 0; k < KIND_COUNT; ++k) {
			const auto &d = species_data[k];
			StepProfile &s = step_profiles[k];
			s.range = d.get("step_range", 0.);
			s.spacing = d.get("step_spacing", 0.);
			s.minimum = d.get("min_step", 0.);
		}
	}

	PackedVector3Array footsteps(Vector3 ear, double radius, int limit) {
		std::vector<std::pair<real_t, int>> nearby;
		visit(ear, ear, radius, [&](int i) {
			const Walker &w = walkers[i];
			if (w.buried || w.airborne || ground_paused(i) || !w.moving) return;
			const StepProfile &s = step_profiles[w.kind];
			const real_t distance = ear.distance_squared_to(points[i]);
			if (distance >= radius * radius || (s.range > 0 && distance >= s.range * s.range)) return;
			if (mixed && flat(w.velocity).length_squared() <= s.minimum * s.minimum) return;
			nearby.emplace_back(distance, i);
		});
		int n = CLAMP(limit, 0, int(nearby.size()));
		std::partial_sort(nearby.begin(), nearby.begin() + n, nearby.end());
		PackedVector3Array result;
		if (mixed && foot_contacts.size() < walkers.size()) foot_contacts.resize(walkers.size());
		for (int j = 0; j < n; ++j) {
			const int i = nearby[j].second;
			const Walker &w = walkers[i];
			const StepProfile &s = step_profiles[w.kind];
			real_t speed = w.velocity.length();
			if (mixed && s.spacing > 0) {
				FootContact &track = foot_contacts[i];
				const real_t travel = flat(points[i] - track.last).length();
				const bool consecutive = track.generation == ids[i] && track.frame == tick - 1;
				track.generation = ids[i];
				track.frame = tick;
				track.last = points[i];
				if (!consecutive || travel > .35f) {
					track.distance = 0;
					continue;
				}
				speed = travel * 60;
				if (speed < s.minimum) continue;
				if (w.kind != K_RIPPER || (size_t(i) < routes.size() &&
						(routes[i].stage == RAMP || routes[i].stage == LEDGE))) {
					const real_t spacing = std::max(s.spacing, speed * .11f);
					track.distance += travel;
					if (track.distance < spacing) continue;
					track.distance = std::fmod(track.distance, spacing);
				} else if (!w.contact) continue;
			} else if (!w.contact) continue;
			result.push_back(points[i]);
			result.push_back(Vector3(i, speed, w.kind));
		}
		return result;
	}

	PackedInt32Array population() const {
		int live = 0, wounded = 0, inside = 0;
		for (int i = 0; i < ids.size(); ++i) {
			if (!ids[i]) continue;
			const Walker &w = walkers[i];
			++live;
			if (w.hp < w.max_hp) ++wounded;
			if (w.inside && !w.buried) ++inside;
		}
		PackedInt32Array counts;
		counts.push_back(live);
		counts.push_back(wounded);
		counts.push_back(inside);
		return counts;
	}

	Array artillery(double min_z, double max_z) const {
		PackedVector3Array contacts, velocities;
		PackedByteArray weights;
		PackedFloat32Array armor;
		for (int i = 0; i < ids.size(); ++i) {
			if (!ids[i] || points[i].z <= min_z || points[i].z > max_z ||
					off_ground(i) || !sensor_visible(i) || (mixed && role_confined(i))) continue;
			weights.push_back(walkers[i].kind == K_CRUSHER ? 2 : int(anatomy[walkers[i].kind].heavy));
			armor.push_back(body_protection(i));
			contacts.push_back(points[i] + Vector3(0, walkers[i].aim_y, 0));
			velocities.push_back(walkers[i].velocity);
		}
		Array result;
		result.push_back(contacts);
		result.push_back(velocities);
		result.push_back(weights);
		result.push_back(armor);
		return result;
	}

	// T-5 shares one count for both guns. The first n entries are
	// group sizes, the next n count heavy members (a super tank counts
	// once). Use the predicted contacts in caller order. The live hit
	// grid represents a different instant and must remain untouched.
	PackedInt32Array artillery_counts(const PackedVector3Array &predicted, const PackedByteArray &weights,
			double radius_squared) const {
		const int64_t n = predicted.size();
		if (!n || n > INT32_MAX || weights.size() != n || !(radius_squared > 0) || !std::isfinite(radius_squared)) return {};
		PackedInt32Array result;
		if (result.resize(2 * n) != 0) return {};
		int32_t *total = result.ptrw(), *heavy = total + n;
		const Vector3 *p = predicted.ptr();
		const uint8_t *weight = weights.ptr();
		// As in cluster_sizes, cells only reject distant pairs. Padding
		// covers rounding at a boundary. The 3D test stays strict.
		const double width = std::max(1., std::sqrt(radius_squared) * 1.000001);
		auto cell = [width](real_t v) {
			return int(std::clamp(std::floor(double(v) / width), double(INT32_MIN + 1), double(INT32_MAX - 1)));
		};
		std::unordered_map<uint64_t, std::vector<int>> bins;
		for (int i = 0; i < n; ++i) {
			if (!p[i].is_finite()) return {};
			const int x = cell(p[i].x), z = cell(p[i].z);
			int count = 1, heavy_count = weight[i] != 0;
			for (int dx = -1; dx <= 1; ++dx) {
				for (int dz = -1; dz <= 1; ++dz) {
					auto it = bins.find(key_at(x + dx, z + dz));
					if (it == bins.end()) continue;
					for (int j : it->second) {
						if (p[i].distance_squared_to(p[j]) >= radius_squared) continue;
						++count;
						++total[j];
						heavy_count += weight[j] != 0;
						heavy[j] += weight[i] != 0;
					}
				}
			}
			total[i] = count;
			heavy[i] = heavy_count;
			bins[key_at(x,z)].push_back(i);
		}
		return result;
	}

	// Resolve the entire blast against this step's index. Scene effects
	// run afterwards and cannot invalidate the remaining candidates.
	Array area_hits(Vector3 point, Vector3 normal, double amount, double radius, double penetration, bool blast, int mask, bool mine = false,
			bool fragments = false, int64_t direct = 0) {
		PackedVector3Array impacts, locations;
		PackedInt64Array deaths;
		auto *space = world.is_valid() ? world->get_direct_space_state() : nullptr;
		if (space && amount > 0 && radius > 0 && std::isfinite(radius) && point.is_finite()) {
			auto ray = PhysicsRayQueryParameters3D::create(point + normal * .08f, point);
			ray->set_collision_mask(mask);
			const auto slots = candidates(point, point, radius, true);
			for (int j = 0; j < slots.size(); ++j) {
				int i = slots[j];
				if (mine && (walkers[i].buried || off_ground(i))) continue;
				int64_t id = ids[i];
				if (fragments && (id == direct || !air_kind(walkers[i].kind))) continue;
				Vector3 center = hit_center(i);
				double distance = point.distance_to(center);
				if (distance >= radius) continue;
				if (!blast) {
					ray->set_to(center);
					if (!space->intersect_ray(ray).is_empty()) continue;
				}
				double power = amount * Math::lerp(1., fragments ? .45 : blast ? .42 : .36, distance / radius);
				Vector3 direction = ((blast || fragments) ? center - point : point - center).normalized();
				int result = damage_hit(id, -1, power, center, direction, penetration, true);
				if (!result) continue;
				impacts.push_back(center);
				locations.push_back(result & 4 ? fatal_point : points[i]);
				deaths.push_back(result & 4 ? id : 0);
			}
		}
		Array result;
		result.push_back(impacts);
		result.push_back(deaths);
		result.push_back(locations);
		return result;
	}
