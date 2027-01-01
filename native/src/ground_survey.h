#pragma once
#include <algorithm>
#include <cmath>
#include <limits>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/vector2i.hpp>

namespace godot {

// The two height fields are immutable. Use the same triangle diagonal and
// evaluation order as the authored terrain, including the outermost cells.
class AsterGroundSurvey : public RefCounted {
	GDCLASS(AsterGroundSurvey, RefCounted);
	Vector2 origin;
	Vector2i size;
	real_t step = 0;
	PackedFloat32Array heights;
	PackedByteArray diagonals;

protected:
	static void _bind_methods() {
		ClassDB::bind_method(D_METHOD("setup", "start", "spacing", "shape", "height", "diagonal"), &AsterGroundSurvey::setup);
		ClassDB::bind_method(D_METHOD("sample", "position", "fallback"), &AsterGroundSurvey::sample);
	}

public:
	void setup(Vector2 start, double spacing, Vector2i shape, const PackedFloat32Array &height,
			const PackedByteArray &diagonal) {
		ERR_FAIL_COND(!start.is_finite() || !std::isfinite(spacing) || spacing <= 0 ||
				spacing > std::numeric_limits<real_t>::max() || real_t(spacing) <= 0 ||
				shape.x < 2 || shape.y < 2 ||
				height.size() != int64_t(shape.x) * shape.y ||
				diagonal.size() != int64_t(shape.x - 1) * (shape.y - 1));
		origin = start;
		step = spacing;
		size = shape;
		heights = height;
		diagonals = diagonal;
	}

	double sample(Vector2 position, double fallback) const {
		if (!step || !position.is_finite()) return fallback;
		const Vector2 offset = (position - origin) / step;
		if (!offset.is_finite() || offset.x < 0 || offset.y < 0 || offset.x > size.x - 1 + .001 || offset.y > size.y - 1 + .001)
			return fallback;
		const int i = std::min(int(offset.x), size.x - 2), j = std::min(int(offset.y), size.y - 2);
		const double x = std::min(1.f, offset.x - i), y = std::min(1.f, offset.y - j);
		const float *h = heights.ptr() + int64_t(i) * size.y + j;
		const double a = h[0], b = h[size.y], c = h[size.y + 1], d = h[1];
		if (diagonals.ptr()[int64_t(i) * (size.y - 1) + j]) {
			if (x >= y) return (a + (b - a) * x) + y * (c - b);
			return (a + (d - a) * y) + x * (c - d);
		}
		if (x + y <= 1.) return a + x * (b - a) + y * (d - a);
		return c + (1. - x) * (d - c) + (1. - y) * (b - c);
	}
};

} // namespace godot
