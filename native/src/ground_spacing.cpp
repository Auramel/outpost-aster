// Outpost Aster. One instance per assault, called synchronously on the scene
// thread. Buckets own ordinals only. Never retain a scene object or a pointer
// into a packed array across a call.
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/classes/worker_thread_pool.hpp>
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
#include <array>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <vector>

using namespace godot;

namespace {
// Immutable index of the actual, world-space collision faces of Wadi and
// Salt pan. Other colliders (including tanks) are checked on the scene thread.
// Both eligible species use the same upright 1.13 m capsule at y = .58.
class SandMesh {
	using Point = Vector3;
	static constexpr real_t RADIUS = .52f;
	static constexpr real_t CONTACT = RADIUS + .001f; // CharacterBody3D safe_margin
	static constexpr real_t BOTTOM = .535f;
	static constexpr real_t MIN_UP = .85f;
	static constexpr real_t PAD = .72f; // CONTACT + max step .18 + roundoff
	struct Triangle {
		Point a, b, c, normal;
		real_t x0, z0, x1, z1;
	};
	std::vector<Triangle> triangles;
	std::vector<uint32_t> offsets, indices;
	int x0 = 0, z0 = 0, nx = 0, nz = 0;
	static int tile(real_t x) { return int(std::floor(x * .5f)); }

	// Every possible face of a step is in the starting cell, including
	// motion that crosses the cell boundary. Count, prefix sum, fill.
	template <typename Visit>
	bool tiles(const Triangle &t, Visit visit) const {
		const int l = std::max(0, tile(t.x0 - PAD) - x0);
		const int r = std::min(nx - 1, tile(t.x1 + PAD) - x0);
		const int b = std::max(0, tile(t.z0 - PAD) - z0);
		const int f = std::min(nz - 1, tile(t.z1 + PAD) - z0);
		for (int z = b; z <= f; ++z) {
			for (int x = l; x <= r; ++x) {
				if (!visit(size_t(z) * nx + x)) return false;
			}
		}
		return true;
	}

	bool build(const PackedVector3Array &faces) {
		const int64_t n = faces.size();
		if (!n || n % 3 || n > 6000000) return false;
		const Point *p = faces.ptr();
		Point lo = p[0], hi = p[0];
		for (int64_t i = 0; i < n; ++i) {
			if (!p[i].is_finite()) return false;
			lo = lo.min(p[i]);
			hi = hi.max(p[i]);
		}
		if (lo.x < -1e5f || lo.z < -1e5f || lo.y < -1e5f ||
				hi.x > 1e5f || hi.z > 1e5f || hi.y > 1e5f) return false;
		x0 = tile(lo.x);
		z0 = tile(lo.z);
		nx = tile(hi.x) - x0 + 1;
		nz = tile(hi.z) - z0 + 1;
		if (int64_t(nx) * nz > 4000000) return false;
		offsets.resize(size_t(nx) * nz + 1);
		triangles.reserve(n / 3);
		uint32_t total = 0;
		for (int64_t i = 0; i < n; i += 3) {
			const Point a = p[i], b = p[i+1], c = p[i+2];
			const Point low = a.min(b).min(c), high = a.max(b).max(c);
			Triangle t{a, b, c, (c - a).cross(b - a).normalized(), low.x, low.z, high.x, high.z};
			if (t.normal.y < 0) {
				std::swap(t.b, t.c);
				t.normal = -t.normal;
			}
			if (!tiles(t, [&](size_t j) {
				++offsets[j + 1];
				return ++total <= 32000000;
			})) return false;
			triangles.push_back(t);
		}
		for (size_t j = 1; j < offsets.size(); ++j) offsets[j] += offsets[j - 1];
		indices.resize(total);
		auto cursor = offsets;
		for (uint32_t i = 0; i < triangles.size(); ++i) {
			tiles(triangles[i], [&](size_t j) {
				indices[cursor[j]++] = i;
				return true;
			});
		}
		return true;
	}

	static real_t side(const Point &edge, const Point &v) {
		return edge.x * v.z - edge.z * v.x;
	}
	static real_t horizontal_sq(const Point &v) {
		return v.x * v.x + v.z * v.z;
	}

	// Maximise terrain_y(q) + sqrt(r² - |q - centre|²_xz) over the
	// triangle. For an interior contact the centre-to-contact vector is
	// exactly r*n. Outside, concavity puts an optimum on a violated edge.
	// A tied height keeps the earlier face / directed edge in source order.
	struct Contact {
		real_t y = -1.e10f;
		Point normal;
		bool ambiguous = false;

		void offer(real_t h, const Point &n) {
			const bool tie = std::abs(y - h) <= .0006f;
			if (tie && n.dot(normal) < .995f) ambiguous = true;
			if (h <= y) return;
			if (!tie) ambiguous = false;
			y = h;
			normal = n;
		}

		void edge(const Point &p, const Point &a, const Point &e, real_t r) {
			const Point d = p - a;
			const real_t h2 = horizontal_sq(e);
			if (h2 <= 0) return;
			// Orthogonal projection in XZ. In the vertical plane through
			// the edge the remaining sphere section is a smaller circle.
			const real_t area = side(e, d);
			const real_t spare = r*r*h2 - area*area;
			if (spare < 0) return;
			const real_t rise = std::sqrt(spare / e.length_squared());
			const real_t u = (d.x*e.x + d.z*e.z + e.y*rise) / h2;
			const real_t t = std::clamp(u, real_t(0), real_t(1));
			Point gap = d - e*t;
			if (t == u) {
				gap.y = rise;
			} else {
				// The supporting feature is the endpoint itself.
				const real_t rem = r*r - horizontal_sq(gap);
				if (rem < 0) return;
				gap.y = std::sqrt(rem);
			}
			offer(a.y + e.y*t + gap.y, gap / r);
		}

		void triangle(const Triangle &t, const Point &p, real_t r) {
			const Point &n = t.normal;
			const Point d = p - t.a;
			const real_t y_plane = t.a.y + (r - d.x*n.x - d.z*n.z) / n.y;
			if (y_plane < y - .0006f) return;
			const Point ab = t.b - t.a, bc = t.c - t.b, ca = t.a - t.c;
			const Point centre = d - n*r;
			const bool outside_ab = side(ab, centre) < 0;
			const bool outside_bc = side(bc, centre - ab) < 0;
			const bool outside_ca = side(ca, centre) < 0;
			if (!outside_ab && !outside_bc && !outside_ca) {
				offer(y_plane, n);
				return;
			}
			if (outside_ab) edge(p, t.a, ab, r);
			if (outside_bc) edge(p, t.b, bc, r);
			if (outside_ca) edge(p, t.c, ca, r);
		}
	};

	// Intersect the horizontal step with each projected face. Merge these
	// closed intervals before accepting: support at both ends alone would
	// allow crossing holes or disconnected pieces of a mesh.
	struct Coverage {
		struct Interval { real_t lo, hi; };
		std::array<Interval, 16> spans;
		size_t count = 0;
		real_t end = -1;
		static bool clip(real_t a, real_t b, Interval &span) {
			if (a < 0 && b < 0) return false;
			if (a < 0) span.lo = std::max(span.lo, a / (a - b));
			if (b < 0) span.hi = std::min(span.hi, a / (a - b));
			return span.lo <= span.hi;
		}
		void add(const Triangle &t, const Point &p, const Point &q) {
			if (end == 1) return;
			const Point a = p - t.a, b = q - t.a;
			const Point ab = t.b - t.a, bc = t.c - t.b, ca = t.a - t.c;
			Interval span{0, 1};
			if (!clip(side(ab, a), side(ab, b), span) ||
					!clip(side(bc, p - t.b), side(bc, q - t.b), span) ||
					!clip(side(ca, a), side(ca, b), span)) return;
			if (span.lo == 0) end = std::max(end, span.hi);
			else if (count < spans.size()) spans[count++] = span;
		}
		bool complete() {
			if (end < 0) return false;
			for (size_t i = 0; i < count && end < 1; ++i) {
				const real_t last = end;
				for (size_t j = 0; j < count; ++j) {
					if (spans[j].lo <= end + .00002f) end = std::max(end, spans[j].hi);
				}
				if (last == end) break;
			}
			return end == 1;
		}
	};

	// Continuous clearance of the lower sphere, including interior points
	// of the displacement. For upward facing terrain below the centre this
	// sphere is the lowest part of the upright capsule at every XZ. Any
	// steep, overhead or non-terrain geometry uses the full volume guard.
	static bool edge_clear(const Point &p, const Point &v, const Point &a, const Point &e) {
		const Point w = p - a;
		const real_t vv = v.length_squared(), ee = e.length_squared();
		const real_t ve = v.dot(e), we = w.dot(e), wv = w.dot(v);
		const Point axis = v.cross(e);
		const real_t det = axis.length_squared();
		real_t s = det > 0 ? std::clamp(e.cross(w).dot(axis) / det, real_t(0), real_t(1)) : 0;
		real_t t = (we + s*ve) / ee;
		if (t < 0 || t > 1) {
			t = std::clamp(t, real_t(0), real_t(1));
			if (vv > 0) s = std::clamp((ve*t - wv) / vv, real_t(0), real_t(1));
		}
		return (w + v*s - e*t).length_squared() >= RADIUS*RADIUS;
	}
	static bool face_clear(const Point &p, real_t d, const Triangle &t) {
		if (d >= RADIUS) return true;
		if (d <= 0) return false;
		const Point q = p - t.a - t.normal*d;
		return side(t.b - t.a, q) < 0 || side(t.c - t.b, q - (t.b - t.a)) < 0 ||
				side(t.a - t.c, q) < 0;
	}
	static bool clear(const Triangle &t, const Point &p, const Point &q) {
		const real_t d0 = (p - t.a).dot(t.normal);
		const real_t d1 = (q - t.a).dot(t.normal);
		const real_t low = std::min(d0, d1);
		if (low >= RADIUS) return true;
		// Prove the plane is below the lower centre everywhere inside
		// the swept disk, so the cylinder and top hemisphere stay clear.
		if (low <= 0 || low * low <= CONTACT * CONTACT * horizontal_sq(t.normal)) return false;
		// Distance to the face plane is affine along the step. Its
		// minimum on the triangle is either at an end or on an edge.
		if (!face_clear(p, d0, t) || !face_clear(q, d1, t)) return false;
		const Point v = q - p;
		return edge_clear(p, v, t.a, t.b - t.a) && edge_clear(p, v, t.b, t.c - t.b) &&
				edge_clear(p, v, t.c, t.a - t.c);
	}

	// Cull only if the entire projected swept disk stays off a triangle
	// across a separating edge. Degenerate faces are never used as floors.
	static bool outside(const Point &a, const Point &b, const Point &p, const Point &q) {
		const Point edge = b - a;
		const real_t d = std::max(side(edge, p - a), side(edge, q - a));
		constexpr real_t r = CONTACT + .00025f;
		return d < 0 && d*d > r*r*horizontal_sq(edge);
	}

public:
	enum Code { OK, INVALID, GAP, SLOPE, UNSEATED, CREASE, SWEEP, STALE, DISPLACED, COUNT };
	struct Hit {
		Code code = INVALID;
		Point point{}, normal{};
	};

	bool set(const PackedVector3Array &faces) {
		*this = SandMesh{};
		if (build(faces)) return true;
		*this = SandMesh{};
		return false;
	}

	int64_t count() const { return int64_t(triangles.size()); }
	int64_t bytes() const {
		return int64_t(triangles.capacity() * sizeof(Triangle) +
				(offsets.capacity() + indices.capacity()) * sizeof(uint32_t));
	}

	Hit step(const Point &at, Point motion, const Point &up) const {
		if (indices.empty() || !at.is_finite() || !motion.is_finite() || !up.is_finite() ||
				std::abs(at.x) > 1e5f || std::abs(at.z) > 1e5f || std::abs(at.y) > 1e5f ||
				std::abs(up.length_squared() - 1) > .0001f || motion.y != 0 ||
				motion.length_squared() > (at.z > 220 ? .18*.18 : .01)) return {INVALID};
		if (up.y < MIN_UP) return {SLOPE};
		const int x = tile(at.x) - x0, z = tile(at.z) - z0;
		if (x < 0 || x >= nx || z < 0 || z >= nz) return {GAP};
		if (motion.dot(up) < 0) {
			motion = Point(0, 1, 0).cross(motion).cross(up).normalized() * motion.slide(up).length();
			motion.y = 0;
		}
		Point end = at + motion;
		const real_t left = std::min(at.x, end.x) - CONTACT, right = std::max(at.x, end.x) + CONTACT;
		const real_t back = std::min(at.z, end.z) - CONTACT, front = std::max(at.z, end.z) + CONTACT;
		const size_t cell = size_t(z) * nx + x;
		std::array<uint32_t, 48> local;
		size_t n = 0;
		Coverage covered;
		Contact start, finish;
		for (uint32_t j = offsets[cell]; j < offsets[cell + 1]; ++j) {
			const Triangle &t = triangles[indices[j]];
			if (t.x0 > right || t.x1 < left || t.z0 > front || t.z1 < back) continue;
			if (t.normal.y <= 0) return {SLOPE};
			if (outside(t.a, t.b, at, end) || outside(t.b, t.c, at, end) ||
					outside(t.c, t.a, at, end)) continue;
			// An adjacent steep face may be below both endpoints. Keep
			// it in the support envelope AND sweep, but apply MIN_UP
			// to the actual winning contacts. Reject near-vertical faces.
			if (t.normal.y < .25f) return {SLOPE};
			if (n == local.size()) return {SWEEP};
			local[n++] = indices[j];
			covered.add(t, at, end);
			start.triangle(t, at, CONTACT);
			finish.triangle(t, end, CONTACT);
		}
		if (!covered.complete() || start.y < -1.e9f || finish.y < -1.e9f) return {GAP};
		// Check the highest support at BOTH ends. In particular an already
		// buried body in Wadi must never continue on a lower surface, even
		// if the previous normal and the proposed displacement agree.
		if (std::abs(start.y - (at.y + BOTTOM)) > .02f) return {DISPLACED};
		if (std::abs(start.y - (at.y + BOTTOM)) >= .0035f || start.ambiguous ||
				start.normal.y < MIN_UP || start.normal.dot(up) < .995) return {UNSEATED};
		if (finish.normal.y < MIN_UP) return {SLOPE};
		end.y = finish.y - BOTTOM;
		const Point travel = end - at;
		if (finish.ambiguous || finish.normal.dot(up) < .995 ||
				start.normal.dot(finish.normal) < .995 || std::abs(travel.y) >= .075 ||
				std::abs(travel.dot(up)) >= .005) return {CREASE};

		const Point p = at + Point(0, BOTTOM, 0), q(end.x, finish.y, end.z);
		for (size_t i = 0; i < n; ++i) {
			if (!clear(triangles[local[i]], p, q)) return {SWEEP};
		}
		return {OK, end, finish.normal};
	}
};
} // namespace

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
	// Previous validated step and the next speculative result share a slot.
	// Inactive or reassigned slots cannot contribute a predicted movement.
	struct Plan {
		int64_t id = 0;
		Vector3 at, goal, direction;
		real_t squared = 0, distance = 0;
		double weight = 0, arrival = 0, speed = 0, delta = 0;
		int64_t generation = 0;
		int32_t visits = 0, accepted = 0;
		std::array<int32_t, 24> nearby{};
		bool active = false, prepared = false, predicted = false;
		Vector3 gait, motion, up;
		SandMesh::Hit hit;
		void solve(const Vector3 &position, const Vector3 &target) {
			at = position;
			goal = target;
			Vector3 offset = goal - at;
			offset.y = 0;
			squared = offset.length_squared();
			distance = offset.length();
			direction = offset.normalized();
			const double t = std::clamp((double(distance) - 0.48) / (1.85 - 0.48), 0.0, 1.0);
			weight = t * t * (3.0 - 2.0 * t);
		}
	};
	SandMesh sand;
	int64_t build_ns = 0;
	std::vector<Plan> plans;
	std::vector<Member> members;
	std::vector<Cell> table;
	double width = 2.0, spacing = 1.68, heavy = 3.0;
	int64_t revision = 0;
	struct Stats {
		int64_t grids = 0, queries = 0, visits = 0, accepted = 0, stale = 0;
		int64_t copy_bytes = 0, copy_ns = 0, grid_ns = 0, solve_ns = 0;
		int64_t prepared = 0, reused = 0, replanned = 0, plan_ns = 0;
		int64_t batches = 0, parallel_batches = 0, wait_ns = 0, steering_reused = 0;
		int64_t sand_queries = 0, sand_prepared = 0, sand_reused = 0, sand_live = 0, sand_ns = 0;
		std::array<int64_t, SandMesh::COUNT> sand_codes{};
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

	struct Counts {
		int32_t visits = 0, accepted = 0;
	};

	Vector3 spacing_from(const Vector3 *p, int64_t id, bool tank, const Vector3 &at,
			const Vector3 &direction, Counts &count, Plan *cache = nullptr) const {
		const Vector3 lateral(-direction.z, 0, direction.x);
		double steer_sum = 0.0, brake = 0.0;
		each_neighbor(cell(at.x), cell(at.z), [&](int32_t i) {
			const Member &other = members[i];
			if (other.id == id) {
				return;
			}
			if (cache && size_t(count.visits) < cache->nearby.size()) cache->nearby[count.visits] = i;
			++count.visits;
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
			++count.accepted;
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
		return ahead + side;
	}

	// All ranges read the same positions, grid and mesh. Only one range
	// writes a particular plan. Neither packed arrays nor scene handles
	// cross the worker boundary. The caller waits before any live updates.
	struct RangeCounts {
		int32_t prepared = 0, support = 0;
	};
	std::vector<RangeCounts> ranges;
	std::vector<Vector3> snapshot;
	static constexpr size_t CHUNK = 64;

	void batch_range(size_t part) {
		const size_t end = std::min((part + 1) * CHUNK, plans.size());
		RangeCounts totals;
		for (size_t i = part * CHUNK; i < end; ++i) {
			Plan &p = plans[i];
			const bool active = p.active;
			p.active = false;
			p.prepared = false;
			p.predicted = false;
			const Vector3 &at = snapshot[i];
			if (!p.id || p.id != members[i].id || !at.is_finite() || !p.goal.is_finite()) continue;
			p.solve(at, p.goal);
			++totals.prepared;
			if (p.squared < p.arrival || !active || members[i].tank ||
					p.hit.code != SandMesh::OK || p.hit.point != at) continue;
			p.gait = p.direction;
			if (p.weight > 0) {
				Counts count;
				const Vector3 adjusted = spacing_from(snapshot.data(), p.id, false, at, p.direction, count, &p);
				if (size_t(count.visits) > p.nearby.size()) continue;
				p.gait = p.direction.lerp(adjusted, real_t(p.weight));
				p.visits = count.visits;
				p.accepted = count.accepted;
			}
			p.prepared = true;
			// A repeated goal is only a prediction. Do not extrapolate a
			// contact after a knockback, lost support, or cancelled step.
			if (!(p.delta > 0 && p.delta <= .017 && p.speed > 0)) continue;
			const double speed = std::min(p.speed, double(p.distance) / p.delta);
			const Vector3 velocity(real_t(p.gait.x * speed), 0, real_t(p.gait.z * speed));
			p.up = p.hit.normal;
			p.motion = velocity * real_t(p.delta);
			p.hit = sand.step(at, p.motion, p.up);
			p.predicted = true;
			++totals.support;
		}
		ranges[part] = totals;
	}

	// Validate cached slot coordinates only, without hashing cells or
	// evaluating distances again. Ordinary steps from the same batch
	// intentionally use simultaneous steering. A death, external push or
	// unexpected correction makes the live grid authoritative instead.
	bool current(const Plan &p, const Vector3 *live) const {
		for (int32_t j = 0; j < p.visits; ++j) {
			const int32_t i = p.nearby[j];
			if (live[i] == snapshot[i]) continue;
			const Plan &other = plans[i];
			if (!other.active || other.hit.point != live[i]) return false;
		}
		return true;
	}

	static void run_chunk(void *context, uint32_t part) {
		static_cast<AsterGroundSpacing *>(context)->batch_range(part);
	}

protected:
	static void _bind_methods() {
		ClassDB::bind_method(D_METHOD("set_sand", "faces"), &AsterGroundSpacing::set_sand);
		ClassDB::bind_method(D_METHOD("sand_step", "slot", "id", "at", "motion", "up", "generation", "speed", "delta"),
				&AsterGroundSpacing::sand_step, DEFVAL(0.), DEFVAL(0.));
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
			if (plans[i].id != identities[i]) plans[i] = Plan{};
			plans[i].predicted = false;
			plans[i].prepared = false;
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
		Counts count;
		const Vector3 result = spacing_from(points.ptr(), id, tank, at, direction, count);
		stats.visits += count.visits;
		stats.accepted += count.accepted;
		if (profile) stats.solve_ns += elapsed_ns(started);
		return result;
	}

	bool set_sand(const PackedVector3Array &faces) {
		const auto start = Clock::now();
		std::fill(plans.begin(), plans.end(), Plan{});
		const bool valid = sand.set(faces);
		build_ns = elapsed_ns(start);
		return valid;
	}

	void prepare_walks(const PackedVector3Array &points, int64_t epoch) {
		if (epoch != revision || size_t(points.size()) != members.size() || plans.empty()) return;
		const auto start = profile ? Clock::now() : Clock::time_point{};
		snapshot.resize(plans.size());
		std::copy_n(points.ptr(), plans.size(), snapshot.data());
		stats.copy_bytes += int64_t(plans.size() * sizeof(Vector3));
		if (profile) stats.copy_ns += elapsed_ns(start);
		const size_t parts = (plans.size() + CHUNK - 1) / CHUNK;
		ranges.resize(parts);
		WorkerThreadPool *pool = parts >= 4 ? WorkerThreadPool::get_singleton() : nullptr;
		// Reserve the last range for the scene thread. A single group ID
		// owns the other ranges, irrespective of how many bugs are alive.
		const int64_t group = pool ? pool->add_native_group_task(run_chunk, this,
				int(parts - 1), std::min(int(parts - 1), 3), true) : -1;
		if (group >= 0) {
			batch_range(parts - 1);
			const auto wait = profile ? Clock::now() : Clock::time_point{};
			pool->wait_for_group_task_completion(group);
			if (profile) stats.wait_ns += elapsed_ns(wait);
			++stats.parallel_batches;
		} else {
			for (size_t i = 0; i < parts; ++i) batch_range(i);
		}
		for (const RangeCounts &r : ranges) {
			stats.prepared += r.prepared;
			stats.sand_prepared += r.support;
		}
		++stats.batches;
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
			p.prepared = false;
			p.predicted = false;
			++stats.replanned;
		} else {
			++stats.reused;
		}
		if (p.arrival != arrival) {
			p.arrival = arrival;
			p.prepared = false;
			p.predicted = false;
		}
		Vector3 gait = p.direction;
		if (p.squared >= arrival && p.weight > 0) {
			if (p.prepared && points.ptr()[slot] == at && current(p, points.ptr())) {
				gait = p.gait;
				++stats.queries;
				++stats.steering_reused;
				stats.visits += p.visits;
				stats.accepted += p.accepted;
			} else {
				const Vector3 adjusted = steer(points, epoch, id, false, at, gait);
				gait = gait.lerp(adjusted, real_t(p.weight));
			}
		}
		p.prepared = false;
		return Basis(p.direction, gait, Vector3(p.squared, p.distance, 0));
	}

	// The caller owns eligibility and live non-sand clearance. x and y
	// are the destination and normal only when z.x == 1. No scene writes.
	Basis sand_step(int64_t slot, int64_t id, const Vector3 &at, const Vector3 &motion,
			const Vector3 &up, int64_t generation, double speed, double delta) {
		const auto start = profile ? Clock::now() : Clock::time_point{};
		SandMesh::Hit hit{SandMesh::STALE};
		if (slot >= 0 && size_t(slot) < members.size() && id && members[slot].id == id &&
				!members[slot].tank && generation > 0) {
			Plan &p = plans[slot];
			if (!p.generation || p.generation == generation) {
				if (p.predicted && p.id == id && p.at == at && p.motion == motion && p.up == up &&
						p.speed == speed && p.delta == delta) {
					hit = p.hit;
					++stats.sand_reused;
				} else {
					hit = sand.step(at, motion, up);
					++stats.sand_live;
				}
			}
			p.predicted = false;
			p.active = p.id == id && p.at == at && hit.code == SandMesh::OK;
			p.generation = generation;
			p.speed = speed;
			p.delta = delta;
			p.hit = hit;
		}
		++stats.sand_codes[hit.code];
		++stats.sand_queries;
		if (profile) stats.sand_ns += elapsed_ns(start);
		return Basis(hit.code == SandMesh::OK ? hit.point : at, hit.normal,
				Vector3(hit.code == SandMesh::OK ? 1 : 0, hit.code == SandMesh::DISPLACED ? 1 : 0, 0));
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
		result["sand_triangles"] = sand.count();
		result["sand_bytes"] = sand.bytes();
		result["sand_build_ns"] = build_ns;
		result["batches"] = stats.batches;
		result["parallel_batches"] = stats.parallel_batches;
		result["wait_ns"] = stats.wait_ns;
		result["steering_reused"] = stats.steering_reused;
		result["sand_queries"] = stats.sand_queries;
		result["sand_prepared"] = stats.sand_prepared;
		result["sand_reused"] = stats.sand_reused;
		result["sand_live"] = stats.sand_live;
		result["sand_ns"] = stats.sand_ns;
		result["sand_ok"] = stats.sand_codes[SandMesh::OK];
		Dictionary reasons;
		static constexpr const char *names[] = {"ok", "invalid", "gap", "slope", "unseated", "crease", "sweep", "stale", "displaced"};
		for (size_t i = 0; i < stats.sand_codes.size(); ++i) reasons[names[i]] = stats.sand_codes[i];
		result["sand_codes"] = reasons;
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
