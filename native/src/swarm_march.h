// Isolated open-sand trial. Slot numbers are stable for the whole run.
// Use the same triangle index and steering rules as HQ-14.
#pragma once
#include <godot_cpp/variant/packed_float32_array.hpp>

class AsterSwarmMarch : public RefCounted {
	GDCLASS(AsterSwarmMarch, RefCounted);
	Ref<AsterGroundSpacing> grid;
	SandMesh floor;
	PackedVector3Array points, goals;
	PackedInt64Array ids;
	PackedByteArray tanks;
	struct Walker {
		Vector3 up, gait;
		Vector2 tilt;
		real_t yaw = 0;
		double stride = 0;
		int next = 0;
	};
	std::vector<Walker> walkers;
	int tick = 0;
	int64_t epoch = 0;
	Vector3 distances;
	real_t speed = 0;

protected:
	static void _bind_methods() {
		ClassDB::bind_method(D_METHOD("setup", "faces", "starts", "targets", "phases", "rate", "spacing"), &AsterSwarmMarch::setup);
		ClassDB::bind_method(D_METHOD("advance", "delta"), &AsterSwarmMarch::advance);
		ClassDB::bind_method(D_METHOD("positions"), &AsterSwarmMarch::positions);
		ClassDB::bind_method(D_METHOD("instances"), &AsterSwarmMarch::instances);
	}

public:
	bool setup(const PackedVector3Array &faces, const PackedVector3Array &starts, const PackedVector3Array &targets,
			const PackedFloat32Array &phases, double rate, Vector3 spacing) {
		const int64_t n = starts.size();
		walkers.clear();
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
		walkers.reserve(n);
		for (int32_t i = 0; i < n; ++i) {
			Walker w;
			ids[i] = i + 1;
			w.stride = phases[i];
			if (!goals[i].is_finite() || !std::isfinite(w.stride) || !floor.march_floor(points[i], w.up)) {
				walkers.clear();
				return false;
			}
			walkers.push_back(w);
		}
		return true;
	}

	bool advance(double delta) {
		if (walkers.empty() || !(delta > 0 && delta <= .017)) return false;
		if (tick % 6 == 0) epoch = grid->rebuild(points, ids, tanks, distances.x, distances.y, distances.z);
		Vector3 *live = points.ptrw();
		const Vector3 vertical(0, 1, 0);
		for (size_t i = 0; i < walkers.size(); ++i) {
			Walker &w = walkers[i];
			const Vector3 at = live[i];
			Vector3 path = goals[i] - at;
			path.y = 0;
			const real_t remaining = path.length_squared();
			if (remaining <= .25f) return false; // a route ended inside the sample
			if (tick >= w.next) {
				const Vector3 direction = path.normalized();
				w.gait = grid->steer(points, epoch, ids[i], false, at, direction);
				// Reconsider each step while avoiding a neighbour or on a grade.
				const bool tight = w.gait != direction || w.up.y < .95f;
				w.next = tick + (tight || remaining < 40*40 ? 1 : (remaining < 90*90 ? 4 : 12));
			}
			Vector3 motion = w.gait * real_t(speed * delta);
			if (motion.dot(w.up) < 0) {
				motion = vertical.cross(motion).cross(w.up).normalized() * motion.slide(w.up).length();
				motion.y = 0;
			}
			Vector3 end = at + motion;
			if (!floor.march_floor(end, w.up)) return false;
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
	PackedFloat32Array instances() const {
		PackedFloat32Array data;
		data.resize(walkers.size() * 16);
		float *row = data.ptrw();
		for (size_t i = 0; i < walkers.size(); ++i) {
			const Walker &w = walkers[i];
			const Basis basis = Basis::from_euler(Vector3(w.tilt.x, w.yaw, w.tilt.y));
			for (int r = 0; r < 3; ++r) {
				for (int c = 0; c < 3; ++c) *row++ = basis[r][c];
				*row++ = points[i][r];
			}
			const double cycle = (w.stride - .27) / 10.;
			*row++ = float(cycle - std::floor(cycle));
			*row++ = 0;
			*row++ = 0;
			*row++ = 0;
		}
		return data;
	}
};
