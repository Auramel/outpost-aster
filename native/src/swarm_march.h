// Slot numbers stay stable through the march and precise combat.
// Use the same triangle index and steering rules as HQ-14.
#pragma once
#include "garrison_limits.h"
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>

class AsterSwarmMarch : public RefCounted {
	GDCLASS(AsterSwarmMarch, RefCounted);
	Ref<AsterGroundSpacing> grid;
	SandMesh floor;
	PackedVector3Array points, goals;
	PackedInt64Array ids;
	PackedByteArray tanks;
	struct Walker {
		int kind = 0, action = 0;
		bool buried = false;
		real_t base_speed = 0, aim_y = .64f, kick = 0;
		double action_phase = 0;
		Vector3 home;
		Vector3 up, gait;
		Vector2 tilt;
		real_t yaw = 0;
		double stride = 0;
		real_t walk_weight = 0;
		Vector2 last_clip = Vector2(0, -1), blend_from;
		int blend_tick = -10;
		int next = 0;
		bool detailed = false;
		Vector3 corpse;
		double fall_left = 0;
		Vector3 velocity;
		real_t rate = 1;
		real_t exit_z = 0;
		real_t hp = 0, max_hp = 0, leg_factor = 1, windup = 0, strike_left = 0, flinch = 0;
		bool tail_disabled = false, inside = false, airborne = false, moving = true, contact = false;
		Vector3 recoil, destination;
		uint64_t missing = 0;
		double phase = 0;
		int half_stride = 0;
	};
	std::vector<Walker> walkers;
	int tick = 0;
	int64_t epoch = 0;
	Vector3 distances;
	real_t speed = 0;

	Ref<World3D> world;
	Ref<PhysicsShapeQueryParameters3D> clearance;
	Vector3 player;
	real_t combat_radius = 0;
	double boundary = 0, fall_time = 0;
	int falling = 0;
	PackedInt32Array contacts;

protected:
	static void _bind_methods() {
		bind_species();
		bind_air();
		bind_combat();
		bind_garrison_combat();
		bind_view();
		bind_contacts();
		ClassDB::bind_method(D_METHOD("reinforce", "starts", "destinations", "attributes", "offsets", "throat", "kinds"), &AsterSwarmMarch::reinforce, DEFVAL(PackedInt32Array()));
		bind_routes();
		bind_damage();
		ClassDB::bind_method(D_METHOD("setup", "faces", "starts", "targets", "phases", "rate", "spacing"), &AsterSwarmMarch::setup);
		ClassDB::bind_method(D_METHOD("advance", "delta"), &AsterSwarmMarch::advance);
		ClassDB::bind_method(D_METHOD("positions"), &AsterSwarmMarch::positions);
		ClassDB::bind_method(D_METHOD("draw_instances", "eye"), &AsterSwarmMarch::draw_instances);
		ClassDB::bind_method(D_METHOD("instances"), &AsterSwarmMarch::instances);
		ClassDB::bind_method(D_METHOD("orbital", "center", "radius", "duration"), &AsterSwarmMarch::orbital);
		ClassDB::bind_method(D_METHOD("falling_count"), &AsterSwarmMarch::falling_count);
		ClassDB::bind_method(D_METHOD("aim", "slot"), &AsterSwarmMarch::aim);
		ClassDB::bind_method(D_METHOD("battle", "world", "clearance", "rates", "throat", "radius"), &AsterSwarmMarch::battle);
		ClassDB::bind_method(D_METHOD("approach", "delta", "observer", "front"), &AsterSwarmMarch::approach);
		ClassDB::bind_method(D_METHOD("along", "from", "to", "radius", "flat"), &AsterSwarmMarch::along);
		ClassDB::bind_method(D_METHOD("transfer", "slot"), &AsterSwarmMarch::transfer);
		ClassDB::bind_method(D_METHOD("choose_wall", "x", "outer", "walls"), &AsterSwarmMarch::choose_wall);
		ClassDB::bind_method(D_METHOD("strike", "same", "delay", "windup", "power", "factor"), &AsterSwarmMarch::strike);
	}

public:
#include "swarm_air.h"
#include "swarm_species.h"
#include "swarm_combat.h"
#include "garrison_combat.h"
#include "swarm_view.h"
#include "swarm_routes.h"
#include "swarm_recovery.h"
#include "swarm_damage.h"
#include "swarm_reserve.h"
#include "swarm_contacts.h"
#include "swarm_flight.h"

	bool setup(const PackedVector3Array &faces, const PackedVector3Array &starts, const PackedVector3Array &targets,
			const PackedFloat32Array &phases, double rate, Vector3 spacing) {
		const int64_t n = starts.size();
		walkers.clear();
		ground_batch.next.clear();
		ids.clear();
		indexed = false;
		buckets.clear();
		for (auto &rig : rigs) rig = Rig();
		trace_radius = 4.f;
		streams.clear();
		injuries.clear();
		clear_species();
		samples = 0;
		if (++generation >= 0x80000000u) return false;
		world.unref();
		falling = 0;
		clearance.unref();
		contacts.clear();
		if (n < 1 || n > INT32_MAX || targets.size() != n || phases.size() != n ||
				!(rate > 0 && rate <= 10) || !spacing.is_finite() ||
				spacing.x <= 0 || spacing.y <= 0 || spacing.z <= 0 || !floor.set(faces)) return false;
		grid.instantiate();
		goals = targets;
		points = starts;
		speed = real_t(rate);
		distances = spacing;
		tick = 0;
		ids.resize(n);
		tanks.resize(n);
		tanks.fill(0);
		first_free = int(n);
		walkers.reserve(n);
		for (int32_t i = 0; i < n; ++i) {
			Walker w;
			ids[i] = (int64_t(generation) << 32) | (i + 1);
			w.base_speed = speed;
			w.home = points[i];
			w.phase = i % 37;
			w.destination = goals[i];
			w.half_stride = int(phases[i] * 2);
			w.stride = phases[i];
			if (!goals[i].is_finite() || !std::isfinite(w.stride) || !floor.march_floor(points[i], w.up)) {
				walkers.clear();
				return false;
			}
			walkers.push_back(w);
		}
		return true;
	}

	bool battle(const Ref<World3D> &scene, const Ref<PhysicsShapeQueryParameters3D> &query,
			const PackedFloat32Array &rates, double throat, double radius) {
		if (scene.is_null() || query.is_null() || size_t(rates.size()) != walkers.size()) return false;
		for (int i = 0; i < rates.size(); ++i) {
			if (!(rates[i] >= 1 && rates[i] * speed <= 10)) return false;
			walkers[i].rate = rates[i];
			walkers[i].exit_z = points[i].z - throat;
		}
		world = scene;
		clearance = query;
		combat_radius = radius;
		return true;
	}

	PackedVector3Array aim(int slot) const {
		PackedVector3Array data;
		if (slot >= 0 && size_t(slot) < walkers.size() && !walkers[slot].detailed) {
			data.push_back(hit_center(slot));
			data.push_back(walkers[slot].velocity);
		}
		return data;
	}

	// Candidates only. The original joints and triangles decide a bullet hit.
	PackedInt32Array along(Vector3 from, Vector3 to, double radius, bool flat) const {
		if (indexed) return candidates(from, to, radius, flat);
		PackedInt32Array result;
		if (flat) from.y = to.y = 0;
		const Vector3 d = to - from;
		const real_t length = d.length_squared();
		for (int i = 0; i < points.size(); ++i) {
			if (walkers[i].detailed) continue;
			Vector3 p = points[i] - from;
			if (flat) p.y = 0;
			const real_t t = length > 0 ? CLAMP(p.dot(d) / length, 0.f, 1.f) : 0;
			if ((p - d * t).length_squared() <= radius * radius) result.push_back(i);
		}
		return result;
	}

	// A slot has one owner. Remove it from both grid and drawing before
	// the precise solver takes over, including mid-frame projectile hits.
	PackedVector3Array transfer(int slot) {
		PackedVector3Array result;
		if (samples || slot < 0 || size_t(slot) >= walkers.size() || walkers[slot].detailed) return result;
		Walker &w = walkers[slot];
		w.detailed = true;
		result.push_back(points[slot]);
		result.push_back(w.up);
		result.push_back(Vector3(w.tilt.x, w.yaw, w.tilt.y));
		result.push_back(Vector3(real_t(w.stride), w.rate, w.exit_z));
		result.push_back(w.velocity);
		retire(slot);
		return result;
	}

	// An orbital impact is immediately lethal irrespective of armour. Keep
	// the last slope and location until the planted death clip has elapsed.
	PackedInt32Array orbital(Vector3 center, double radius, double duration) {
		if (!(duration > 0) || !(radius > 0)) return {};
		PackedInt32Array hits = along(center, center, radius, true);
		fall_time = duration;
		for (int i = 0; i < hits.size(); ++i) {
			int slot = hits[i];
			if (samples) {
				kill(slot);
				continue;
			}
			Walker &w = walkers[slot];
			w.corpse = points[slot];
			w.fall_left = duration;
			w.detailed = true;
			retire(slot);
			++falling;
		}
		return hits;
	}

	int falling_count() const { return falling; }

	PackedInt32Array approach(double delta, Vector3 observer, double front) {
		contacts.clear();
		player = observer;
		boundary = front;
		if (world.is_null() || !advance(delta)) {
			contacts.push_back(-1);
			return contacts;
		}
		return contacts;
	}

	// x, blocking surcharge, outer flag. Preserve the authored order on ties.
	int choose_wall(double x, bool outer, const PackedVector3Array &walls) const {
		double best = INFINITY;
		int index = -1;
		for (int i = 0; i < walls.size(); ++i) {
			const Vector3 &w = walls[i];
			if ((w.z != 0) != outer) continue;
			const double cost = std::abs(w.x - x) + w.y;
			if (cost < best) {
				index = i;
				best = cost;
			}
		}
		return index;
	}

	// Negative means start a windup, zero means wait for contact.
	double strike(bool same, double delay, double windup, double power, double factor) const {
		if (same) return windup > 0 ? 0 : power * factor;
		return delay > 0 ? 0 : -1;
	}

	bool advance(double delta) {
		if (walkers.empty() || !(delta > 0 && delta <= .017)) return false;
		ground_batch.next.clear();
		if (tick % 6 == 0 || spacing_dirty) rebuild_spacing();
		PhysicsDirectSpaceState3D *space = world.is_valid() ? world->get_direct_space_state() : nullptr;
		if (world.is_valid() && !space) return false;
		Vector3 *live = points.ptrw();
		const Vector3 vertical(0, 1, 0);
		for (size_t i = 0; i < walkers.size(); ++i) {
			Walker &w = walkers[i];
			if (w.fall_left > 0) {
				w.fall_left -= delta;
				if (w.fall_left <= 0) species_fall_finished(int(i));
			}
			if (w.detailed) continue;
			const Vector3 at = live[i];
			if (space && (at.z <= boundary || at.distance_squared_to(player) <= 21*21)) {
				contacts.push_back(i);
				continue;
			}
			Vector3 path = goals[i] - at;
			path.y = 0;
			const real_t remaining = path.length_squared();
			if (remaining <= .25f) {
				if (!space) return false;
				contacts.push_back(i);
				continue;
			}
			if (tick >= w.next) {
				const Vector3 direction = path.normalized();
				w.gait = grid->steer(points, epoch, ids[i], false, at, direction);
				// Reconsider each step while avoiding a neighbour or on a grade.
				const bool tight = w.gait != direction || w.up.y < .95f;
				w.next = tick + (tight || remaining < 40*40 ? 1 : (remaining < 90*90 ? 4 : 12));
			}
			real_t rate = speed;
			if (space && w.rate > 1) {
				const real_t blend = Math::smoothstep(220.f, 248.f, at.z) *
						Math::smoothstep(0.f, 14.f, w.exit_z - at.z) *
						Math::smoothstep(combat_radius, combat_radius + 30.f, at.distance_to(player));
				rate *= 1 + (w.rate - 1) * blend;
			}
			Vector3 motion = w.gait * real_t(rate * delta);
			if (motion.dot(w.up) < 0) {
				motion = vertical.cross(motion).cross(w.up).normalized() * motion.slide(w.up).length();
				motion.y = 0;
			}
			Vector3 end = at + motion;
			const Vector3 previous = w.up;
			const bool supported = floor.march_floor(end, w.up);
			if (space) {
				clearance->set_transform(Transform3D(Basis(), (at + end) * .5f + vertical * STANDARD.z));
				if (!supported || w.up.y < .707107f || std::abs(end.y - at.y) > .15f ||
						!space->intersect_shape(clearance, 1).is_empty()) {
					w.up = previous;
					contacts.push_back(i);
					continue;
				}
				w.velocity = w.gait * rate;
			}
			if (!supported) return false;
			// A ridge steeper than the walkable grade acts as a wall on
			// approach. Keep the lateral component instead of climbing it.
			if (w.up.y < .707107f && motion.dot(w.up) < 0) {
				const Vector3 wall = Vector3(w.up.x, 0, w.up.z).normalized();
				end = at + motion.slide(wall);
				if (!floor.march_floor(end, w.up)) return false;
			}
			if (std::abs(end.y - at.y) > .15f) return false;
			live[i] = end;
			w.yaw = real_t(UtilityFunctions::rotate_toward(w.yaw, Math::atan2(-double(w.gait.x), -double(w.gait.z)), 10. * delta));
			const Vector3 up = Basis(vertical, w.yaw).xform_inv(w.up);
			const Vector2 slope(Math::atan2(up.z, up.y), -Math::atan2(up.x, up.y));
			w.tilt = w.tilt.lerp(slope.limit_length(.59f), real_t(delta * 8.5));
			w.stride += Vector2(end.x - at.x, end.z - at.z).length() / 1.36;
		}
		++tick;
		return true;
	}

	PackedVector3Array positions() const { return points; }

	// MultiMesh packs a row-major 3x4 transform followed by INSTANCE_CUSTOM.
	// Only the common root and the distance-driven phase cross into Godot.
	PackedFloat32Array instances() const { return draw_instances(Vector3(INFINITY, 0, 0)); }

	// The nearest point of a batch drives Godot LOD. Group by range
	// and lateral position, never by recycled slot number.
	PackedFloat32Array draw_instances(Vector3 eye) const {
		const bool group = samples && eye.is_finite();
		std::vector<std::pair<int, int>> order;
		if (group) {
			order.reserve(walkers.size());
			for (int i = 0; i < int(walkers.size()); ++i) {
				const Walker &w = walkers[i];
				if (w.detailed && w.fall_left <= 0) continue;
				const Vector3 at = w.detailed ? w.corpse : points[i];
				int band = int(at.distance_to(eye) / 5.f);
				int column = int(at.x * 4);
				order.emplace_back(band * 4096 + (band % 2 ? column : -column), i);
			}
			std::sort(order.begin(), order.end());
		}
		PackedFloat32Array data;
		const size_t n = group ? order.size() : walkers.size();
		if (!n) return data;
		data.resize(n * 16);
		float *row = data.ptrw();
		for (size_t k = 0; k < n; ++k) {
			const size_t i = group ? order[k].second : k;
			const Walker &w = walkers[i];
			if (w.detailed && w.fall_left <= 0) {
				if (samples) continue;
				std::fill_n(row, 16, 0.f);
				row += 16;
				continue;
			}
			const Transform3D pose = root_pose(i);
			const Basis &basis = pose.basis;
			for (int r = 0; r < 3; ++r) {
				for (int c = 0; c < 3; ++c) *row++ = basis[r][c];
				*row++ = pose.origin[r];
			}
			if (samples) {
				const Vector2 animation = clip(i);
				*row++ = animation.x;
				*row++ = animation.y;
				*row++ = float(w.missing);
				*row++ = w.max_hp > 0 ? 1 - w.hp / w.max_hp : 0;
				continue;
			}
			const double cycle = (w.stride - .27) / 10.;
			*row++ = w.fall_left > 0 ? float(1 - w.fall_left / fall_time) : float(cycle - std::floor(cycle));
			*row++ = w.fall_left > 0 ? 1.f : 0.f;
			*row++ = 0;
			*row++ = 0;
		}
		if (samples) data.resize(row - data.ptr());
		return data;
	}
};
