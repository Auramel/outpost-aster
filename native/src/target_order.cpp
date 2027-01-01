#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <algorithm>
#include <vector>
#include "ground_survey.h"
#include "garrison.h"
using namespace godot;

// Geometry and occlusion stay on the main thread. A job spans one gun search.
// Scene references never cross this boundary.
class AsterTargetOrder : public RefCounted {
	GDCLASS(AsterTargetOrder, RefCounted);
	struct Entry {
		float priority;
		real_t squared;
		int32_t id;
		bool operator<(const Entry &b) const {
			if (priority != b.priority) return priority > b.priority;
			if (squared != b.squared) return squared < b.squared;
			return id < b.id;
		}
	};
	std::vector<Entry> scratch;
protected:
	static void _bind_methods() {
		ClassDB::bind_method(D_METHOD("rank_direct", "points", "masks", "priority", "mask", "pivot", "limit_squared"), &AsterTargetOrder::rank_direct);
	}
public:
	PackedInt32Array rank_direct(const PackedVector3Array &points, const PackedByteArray &masks,
			const PackedFloat32Array &priority, int mask, Vector3 pivot, double limit_squared) {
		const int64_t n = points.size();
		ERR_FAIL_COND_V(n != masks.size() || n != priority.size(), PackedInt32Array());
		scratch.clear();
		scratch.reserve(n);
		const auto *positions = points.ptr();
		const auto *bits = masks.ptr();
		const auto *weights = priority.ptr();
		for (int32_t i = 0; i < n; ++i) {
			if (!(bits[i] & mask)) continue;
			const real_t d = pivot.distance_squared_to(positions[i]);
			if (d <= limit_squared) scratch.push_back({weights[i], d, i});
		}
		std::sort(scratch.begin(), scratch.end());
		PackedInt32Array indices;
		indices.resize(scratch.size());
		auto *out = indices.ptrw();
		for (size_t i = 0; i < scratch.size(); ++i) out[i] = scratch[i].id;
		return indices;
	}
};

void register_aster_order() {
	GDREGISTER_CLASS(AsterTargetOrder);
	GDREGISTER_CLASS(AsterGroundSurvey);
	GDREGISTER_CLASS(AsterGarrison);
}
