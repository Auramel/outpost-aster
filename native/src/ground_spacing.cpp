// Outpost Aster. One instance per assault, called synchronously on the scene
// thread. Buckets own ordinals only. Never retain a scene object or a pointer
// into a packed array across a call.
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/basis.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/vector2i.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <vector>

using namespace godot;

class AsterGroundSpacing : public RefCounted {
	GDCLASS(AsterGroundSpacing, RefCounted);

	struct Member {
		int64_t id;
		int32_t next;
		bool tank;
	};
	struct Cell {
		int32_t x = 0, z = 0;
		int32_t first = -1, last = -1;
	};
	// One reused plan per grid ordinal. Only independent geometry can be
	// prepared together. Steering reads live coordinates at consumption.
	struct Plan {
		int64_t id = 0;
		Vector3 at, goal, direction;
		real_t squared = 0, distance = 0;
		double weight = 0;
		void solve(const Vector3 &position, const Vector3 &target) {
			at = position;
			goal = target;
			Vector3 delta = goal - at;
			delta.y = 0;
			squared = delta.length_squared();
			distance = delta.length();
			direction = delta.normalized();
			const double t = std::clamp((double(distance) - 0.48) / (1.85 - 0.48), 0.0, 1.0);
			weight = t * t * (3.0 - 2.0 * t);
		}
	};
	std::vector<Plan> plans;
	std::vector<Member> members;
	std::vector<Cell> table;
	double width = 2.0, spacing = 1.68, heavy = 3.0;
	int64_t revision = 0;
	struct Stats {
		int64_t grids = 0, queries = 0, visits = 0, accepted = 0, stale = 0;
		int64_t copy_bytes = 0, copy_ns = 0, grid_ns = 0, solve_ns = 0;
		int64_t prepared = 0, reused = 0, replanned = 0, plan_ns = 0;
	} stats;
	bool profile = false;
	using Clock = std::chrono::steady_clock;

	static int64_t elapsed_ns(Clock::time_point start) {
		return std::chrono::duration_cast<std::chrono::nanoseconds>(Clock::now() - start).count();
	}

	// Limit fill to one half. Hash collisions change the number of probes,
	// never neighbour order. Signed cells are valid on both sides of zero.
	size_t bucket(int32_t x, int32_t z) const {
		const size_t mask = table.size() - 1;
		size_t i = ((uint32_t(x) * 73856093u) ^ (uint32_t(z) * 19349663u)) & mask;
		while (table[i].first != -1 && (table[i].x != x || table[i].z != z)) {
			i = (i + 1) & mask;
		}
		return i;
	}

	int32_t cell(real_t value) const {
		return int32_t(std::clamp(std::floor(double(value) / width), -2147483647.0, 2147483646.0));
	}

	template <typename Visit>
	void each_neighbor(int32_t x, int32_t z, Visit visit) const {
		if (table.empty()) {
			return;
		}
		// x first, then z, then the original spawn order inside each cell.
		for (int dx = -1; dx <= 1; ++dx) {
			for (int dz = -1; dz <= 1; ++dz) {
				const Cell &c = table[bucket(x + dx, z + dz)];
				for (int32_t i = c.first; i >= 0; i = members[i].next) {
					visit(i);
				}
			}
		}
	}

protected:
	static void _bind_methods() {
		ClassDB::bind_method(D_METHOD("prepare_walks", "points", "epoch"), &AsterGroundSpacing::prepare_walks);
		ClassDB::bind_method(D_METHOD("walk", "points", "epoch", "slot", "id", "at", "goal", "arrival"), &AsterGroundSpacing::walk);
		ClassDB::bind_method(D_METHOD("rebuild", "points", "ids", "tanks", "cell_width", "normal_spacing", "tank_spacing"), &AsterGroundSpacing::rebuild);
		ClassDB::bind_method(D_METHOD("steer", "points", "epoch", "id", "tank", "at", "direction"), &AsterGroundSpacing::steer);
		ClassDB::bind_method(D_METHOD("neighbor_indices", "cell"), &AsterGroundSpacing::neighbor_indices);
		ClassDB::bind_method(D_METHOD("reset_counters", "profiling"), &AsterGroundSpacing::reset_counters);
		ClassDB::bind_method(D_METHOD("counters"), &AsterGroundSpacing::counters);
	}

public:
	int64_t rebuild(const PackedVector3Array &points, const PackedInt64Array &ids,
			const PackedByteArray &tanks, double cell_width, double normal_spacing, double tank_spacing) {
		const Clock::time_point started = profile ? Clock::now() : Clock::time_point{};
		const int64_t count = points.size();
		ERR_FAIL_COND_V(count != ids.size() || count != tanks.size() || count > INT32_MAX, -1);
		ERR_FAIL_COND_V(!(cell_width > 0.0 && normal_spacing > 0.0 && tank_spacing > 0.0), -1);
		width = cell_width;
		spacing = normal_spacing;
		heavy = tank_spacing;

		const int64_t *identities = ids.ptr();
		const uint8_t *classes = tanks.ptr();
		plans.resize(size_t(count));
		members.resize(size_t(count));
		for (int32_t i = 0; i < count; ++i) {
			members[i] = {identities[i], -1, classes[i] != 0};
		}
		// Copy only immutable metadata. Subsequent queries borrow current
		// positions, including changes made earlier in the very same tick.
		stats.copy_bytes += count * (sizeof(int64_t) + sizeof(uint8_t));
		const Clock::time_point copied = profile ? Clock::now() : Clock::time_point{};
		size_t capacity = 8;
		while (capacity < 2 * members.size()) {
			capacity *= 2;
		}
		table.assign(capacity, Cell{});
		const Vector3 *p = points.ptr();
		for (int32_t i = 0; i < count; ++i) {
			// A zero ID marks a burrowing actor, not a vacant world cell.
			if (members[i].id == 0 || !std::isfinite(p[i].x) || !std::isfinite(p[i].z)) {
				continue;
			}
			const int32_t x = cell(p[i].x), z = cell(p[i].z);
			Cell &c = table[bucket(x, z)];
			if (c.first == -1) {
				c = {x, z, i, i};
			} else {
				members[c.last].next = i;
				c.last = i;
			}
		}
		if (profile) {
			stats.copy_ns += std::chrono::duration_cast<std::chrono::nanoseconds>(copied - started).count();
			stats.grid_ns += elapsed_ns(copied);
		}
		++stats.grids;
		return ++revision;
	}

	Vector3 steer(const PackedVector3Array &points, int64_t epoch, int64_t id, bool tank,
			const Vector3 &at, const Vector3 &direction) {
		const Clock::time_point started = profile ? Clock::now() : Clock::time_point{};
		++stats.queries;
		if (epoch != revision || size_t(points.size()) != members.size()) {
			++stats.stale;
			return direction;
		}
		if (members.empty() || !at.is_finite()) {
			return direction;
		}
		const Vector3 *p = points.ptr();
		const Vector3 lateral(-direction.z, 0, direction.x);
		double steer_sum = 0.0, brake = 0.0;
		each_neighbor(cell(at.x), cell(at.z), [&](int32_t i) {
			const Member &other = members[i];
			if (other.id == id) {
				return;
			}
			++stats.visits;
			Vector3 offset = p[i] - at;
			// An invalidated slot has infinite y. Keep membership available
			// to guards and tank pushes until the next regular grid update.
			if (!(std::abs(double(offset.y)) <= 0.8)) {
				return;
			}
			offset.y = 0;
			const double distance_sq = offset.length_squared();
			const double clearance = tank || other.tank ? heavy : spacing;
			if (distance_sq >= clearance * clearance) {
				return;
			}
			++stats.accepted;
			const double closeness = 1.0 - std::sqrt(distance_sq) / clearance;
			const double across = offset.dot(lateral);
			const double sign = std::abs(across) > 0.16 ? (across > 0.0 ? 1.0 : -1.0) : (id < other.id ? 1.0 : -1.0);
			steer_sum -= sign * closeness;
			if (offset.dot(direction) > 0) {
				brake = std::max(brake, closeness * (1.0 - std::abs(across) / clearance));
			}
		});
		// GDScript does scalar arithmetic in double, with each Vector3
		// product rounded to the engine's real_t before the vector sum.
		const Vector3 ahead = direction * real_t(1.0 - brake * 0.53);
		const Vector3 side = lateral * real_t(std::clamp(steer_sum, -0.63, 0.63));
		if (profile) {
			stats.solve_ns += elapsed_ns(started);
		}
		return ahead + side;
	}

	void prepare_walks(const PackedVector3Array &points, int64_t epoch) {
		if (epoch != revision || size_t(points.size()) != members.size()) return;
		const auto start = profile ? Clock::now() : Clock::time_point{};
		const Vector3 *positions = points.ptr();
		for (size_t i = 0; i < plans.size(); ++i) {
			Plan &p = plans[i];
			if (!p.id || p.id != members[i].id || !positions[i].is_finite()) continue;
			p.solve(positions[i], p.goal);
			++stats.prepared;
		}
		if (profile) stats.plan_ns += elapsed_ns(start);
	}

	// A Basis transports three float vectors without allocating a Variant array.
	// No rotation is implied. Reject stale slot ownership before accessing memory.
	Basis walk(const PackedVector3Array &points, int64_t epoch, int64_t slot, int64_t id,
			const Vector3 &at, const Vector3 &goal, double arrival) {
		Plan scratch;
		const bool valid = epoch == revision && slot >= 0 && size_t(slot) < members.size()
				&& members[slot].id == id && size_t(points.size()) == members.size();
		Plan &p = valid ? plans[slot] : scratch;
		if (p.id != id || p.at != at || p.goal != goal) {
			p.solve(at, goal);
			p.id = id;
			++stats.replanned;
		} else {
			++stats.reused;
		}
		Vector3 gait = p.direction;
		if (p.squared >= arrival && p.weight > 0) {
			const Vector3 adjusted = steer(points, epoch, id, false, at, gait);
			gait = gait.lerp(adjusted, real_t(p.weight));
		}
		return Basis(p.direction, gait, Vector3(p.squared, p.distance, 0));
	}

	PackedInt32Array neighbor_indices(const Vector2i &key) const {
		PackedInt32Array indices;
		const int32_t x = std::clamp<int32_t>(key.x, INT32_MIN + 1, INT32_MAX - 1);
		const int32_t z = std::clamp<int32_t>(key.y, INT32_MIN + 1, INT32_MAX - 1);
		each_neighbor(x, z, [&](int32_t i) { indices.push_back(i); });
		return indices;
	}

	void reset_counters(bool profiling) {
		stats = {};
		profile = profiling;
	}

	Dictionary counters() const {
		Dictionary result;
		result["prepared"] = stats.prepared;
		result["reused"] = stats.reused;
		result["replanned"] = stats.replanned;
		result["plan_ns"] = stats.plan_ns;
		result["revision"] = revision;
		result["grids"] = stats.grids;
		result["queries"] = stats.queries;
		result["visits"] = stats.visits;
		result["accepted"] = stats.accepted;
		result["stale"] = stats.stale;
		result["copy_bytes"] = stats.copy_bytes;
		result["copy_ns"] = stats.copy_ns;
		result["grid_ns"] = stats.grid_ns;
		result["solve_ns"] = stats.solve_ns;
		result["profiling"] = profile;
		return result;
	}
};

void register_aster_order();

static void initialize_aster(ModuleInitializationLevel level) {
	if (level == MODULE_INITIALIZATION_LEVEL_SCENE) {
		GDREGISTER_CLASS(AsterGroundSpacing);
		register_aster_order();
	}
}

static void terminate_aster(ModuleInitializationLevel) {}

extern "C" GDExtensionBool GDE_EXPORT aster_init(GDExtensionInterfaceGetProcAddress get_proc,
		GDExtensionClassLibraryPtr library, GDExtensionInitialization *initialization) {
	GDExtensionBinding::InitObject init(get_proc, library, initialization);
	init.register_initializer(initialize_aster);
	init.register_terminator(terminate_aster);
	init.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
	return init.init();
}
