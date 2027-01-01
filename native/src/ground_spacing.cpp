// Outpost Aster. One instance per assault, called synchronously on the scene
// thread. Buckets own ordinals only. Never retain a scene object or a pointer
// into a packed array across a call.
#include <godot_cpp/classes/character_body3d.hpp>
#include <godot_cpp/classes/capsule_shape3d.hpp>
#include <godot_cpp/classes/physics_ray_query_parameters3d.hpp>
#include <godot_cpp/classes/triangle_mesh.hpp>
#include <godot_cpp/classes/multi_mesh.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <unordered_map>
#include <godot_cpp/classes/os.hpp>
#include <godot_cpp/classes/physics_direct_space_state3d.hpp>
#include <godot_cpp/classes/physics_shape_query_parameters3d.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/classes/world3d.hpp>
#include <godot_cpp/classes/worker_thread_pool.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/basis.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/transform3d.hpp>
#include <godot_cpp/variant/typed_array.hpp>
#include <godot_cpp/variant/utility_functions.hpp>
#include <godot_cpp/variant/vector2i.hpp>
#include <godot_cpp/variant/vector3.hpp>
#include <godot_cpp/variant/vector4.hpp>

#include <algorithm>
#include <atomic>
#include <array>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <vector>
#if defined(_MSC_VER)
#include <intrin.h>
#endif

using namespace godot;

namespace {
// Immutable index of the actual, world-space collision faces of Wadi and
// Salt pan. Other colliders (including tanks) are checked on the scene thread.
// The body supplies (radius, total height, centre Y, centre Z). Only the
// longitudinal shapes have a Z offset. Yaw is the live, post-turn angle.
const Vector4 STANDARD(.52f, 1.13f, .58f, 0);
class SandMesh {
	using Point = Vector3;
	static constexpr real_t MARGIN = .001f; // CharacterBody3D safe_margin
	static constexpr real_t MIN_UP = .85f;
	static constexpr real_t PAD = .83f; // max upright radius .64 + margin + .18 step
	struct Face {
		Point a, b, c, normal;
	};
	struct Triangle : Face {
		real_t x0, z0, x1, z1;
	};
	std::vector<Triangle> triangles;
	std::vector<uint32_t> offsets, indices;

	// Each bit refers to an entry, not a triangle: neighbouring cells
	// can share a word. Intersect the two half-metre strips and clip
	// to the cell's range, then visit set bits in source order. The
	// auxiliary index costs one byte per entry, only in a native march.
	struct FloorMask { uint64_t x[4]{}, z[4]{}; };
	std::vector<FloorMask> floor_masks;
	// Upper vertex height for regular height-field cells. Infinity
	// disables the cap bound for the whole cell, including mixed meshes.
	std::vector<real_t> floor_top;
	static real_t cap_height(const Triangle &t) {
		const real_t dx = t.x1 - t.x0, dz = t.z1 - t.z0;
		const real_t hi = MAX(t.a.y, MAX(t.b.y,t.c.y));
		const real_t lo = MIN(t.a.y, MIN(t.b.y,t.c.y));
		// In this small world-space range a rectangular grid triangle
		// has a well-conditioned XZ projection. No holes or adjacency
		// assumptions are made. Both choices of diagonal are allowed.
		if (t.normal.y < .98f || dx < .5f || dx > 2.f || dz < .5f || dz > 2.f ||
				t.x0 < -1024.f || t.x1 > 1024.f || t.z0 < -1024.f || t.z1 > 1024.f ||
				lo < -32.f || hi > 32.f || hi-lo > .4f) return INFINITY;
		auto corner = [&](const Point &p) {
			return (p.x == t.x0 || p.x == t.x1) && (p.z == t.z0 || p.z == t.z1);
		};
		return corner(t.a) && corner(t.b) && corner(t.c) ? hi : INFINITY;
	}

	static constexpr uint32_t INDEX = (1u << 21) - 1;
	static constexpr uint32_t FIRST_X = 1u << 29, FIRST_Z = 1u << 30;
	static void mark_floor(uint64_t *masks, real_t lo, real_t hi, int cell, uint64_t bit) {
		const real_t start = real_t(2 * cell), radius = STANDARD.x + MARGIN;
		for (int k = 0; k < 4; ++k)
			if (lo <= (start + (k+1) * .5f) + radius && hi >= (start + k * .5f) - radius)
				masks[k] |= bit;
	}

	static unsigned first_bit(uint64_t mask) {
#if defined(__GNUC__) || defined(__clang__)
		return unsigned(__builtin_ctzll(mask));
#elif defined(_MSC_VER) && (defined(_M_X64) || defined(_M_ARM64))
		unsigned long index;
		_BitScanForward64(&index,mask);
		return unsigned(index);
#else
		unsigned i = 0;
		while (!(mask & 1u)) { mask >>= 1; ++i; }
		return i;
#endif
	}

	int x0 = 0, z0 = 0, nx = 0, nz = 0;
	static int tile(real_t x) { return int(std::floor(x * .5f)); }

	// Every possible face of an upright step is in the starting cell, including
	// motion that crosses the cell boundary. Count, prefix sum, fill.
	template <typename Visit>
	bool tiles(const Triangle &t, Visit visit) const {
		const int l = std::max(0, tile(t.x0 - PAD) - x0);
		const int r = std::min(nx - 1, tile(t.x1 + PAD) - x0);
		const int b = std::max(0, tile(t.z0 - PAD) - z0);
		const int f = std::min(nz - 1, tile(t.z1 + PAD) - z0);
		for (int z = b; z <= f; ++z) {
			for (int x = l; x <= r; ++x) {
				if (!visit(size_t(z) * nx + x, x, z, l, b)) return false;
			}
		}
		return true;
	}

	bool build(const PackedVector3Array &faces, bool march) {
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
			Triangle t{{a, b, c, (c - a).cross(b - a).normalized()}, low.x, low.z, high.x, high.z};
			if (t.normal.y < 0) {
				std::swap(t.b, t.c);
				t.normal = -t.normal;
			}
			if (!tiles(t, [&](size_t j, int, int, int, int) {
				++offsets[j + 1];
				return ++total <= 32000000;
			})) return false;
			triangles.push_back(t);
		}
		for (size_t j = 1; j < offsets.size(); ++j) offsets[j] += offsets[j - 1];
		indices.resize(total);
		if (march) {
			floor_masks.resize((total + 63) / 64);
			floor_top.assign(size_t(nx) * nz,-INFINITY);
		}
		auto cursor = offsets;
		for (uint32_t i = 0; i < triangles.size(); ++i) {
			const Triangle &t = triangles[i];
			const real_t top = march ? cap_height(t) : 0;
			tiles(t, [&](size_t j, int x, int z, int l, int b) {
				const uint32_t entry = cursor[j]++;
				indices[entry] = i | (x == l ? FIRST_X : 0u) | (z == b ? FIRST_Z : 0u);
				if (march && t.normal.y > .25f) {
					floor_top[j] = MAX(floor_top[j],top);
					FloorMask &m = floor_masks[entry >> 6];
					const uint64_t bit = uint64_t(1) << (entry & 63);
					mark_floor(m.x, t.x0, t.x1, x + x0, bit);
					mark_floor(m.z, t.z0, t.z1, z + z0, bit);
				}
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
		Point vector;
		real_t divisor = 1;
		bool ambiguous = false;

		// The scalar height determines the winner. Divide the three
		// components of an edge normal only on a tie or final selection.
		Point direction() const { return divisor == 1 ? vector : vector / divisor; }

		void offer(real_t h, const Point &n, real_t scale = 1) {
			const bool tie = std::abs(y - h) <= .0006f;
			if (tie && (n / scale).dot(direction()) < .995f) ambiguous = true;
			if (h <= y) return;
			if (!tie) ambiguous = false;
			y = h;
			vector = n;
			divisor = scale;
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
			offer(a.y + e.y*t + gap.y, gap, r);
		}

		// Near-parallel extrusion can produce a vertical side even on
		// smooth sand. Evaluate its edges and the interior tangency in
		// barycentric coordinates, without dividing by the tiny normal Y.
		void steep_side(const Face &t, const Point &p, real_t r) {
			const Point ab = t.b - t.a, ac = t.c - t.a;
			const Point d = p - t.a - t.normal*r;
			auto area = [](const Point &a, const Point &b) {
				return double(a.x) * b.z - double(a.z) * b.x;
			};
			const double det = area(ab, ac);
			if (det != 0) {
				const double u = area(d, ac) / det, v = area(ab, d) / det;
				if (u >= 0 && v >= 0 && u + v <= 1)
					offer(real_t(t.a.y + u*ab.y + v*ac.y + r*t.normal.y), t.normal);
			}
			edge(p, t.a, ab, r);
			edge(p, t.b, t.c - t.b, r);
			edge(p, t.c, -ac, r);
		}

		void triangle(const Face &t, const Point &p, real_t r) {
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
	static bool edge_clear(const Point &p, const Point &v, const Point &a, const Point &e, real_t radius) {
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
		return (w + v*s - e*t).length_squared() >= radius*radius;
	}
	static bool face_clear(const Point &p, real_t d, const Face &t, real_t radius) {
		if (d >= radius) return true;
		if (d <= 0) return false;
		const Point q = p - t.a - t.normal*d;
		return side(t.b - t.a, q) < 0 || side(t.c - t.b, q - (t.b - t.a)) < 0 ||
				side(t.a - t.c, q) < 0;
	}
	static bool clear(const Face &t, const Point &p, const Point &q, real_t radius) {
		const real_t d0 = (p - t.a).dot(t.normal);
		const real_t d1 = (q - t.a).dot(t.normal);
		const real_t low = std::min(d0, d1);
		if (low >= radius) return true;
		// Prove the plane is below the lower centre everywhere inside
		// the swept disk, so the cylinder and top hemisphere stay clear.
		const real_t contact = radius + MARGIN;
		if (low <= 0 || low * low <= contact * contact * horizontal_sq(t.normal)) return false;
		// Distance to the face plane is affine along the step. Its
		// minimum on the triangle is either at an end or on an edge.
		if (!face_clear(p, d0, t, radius) || !face_clear(q, d1, t, radius)) return false;
		const Point v = q - p;
		return edge_clear(p, v, t.a, t.b - t.a, radius) && edge_clear(p, v, t.b, t.c - t.b, radius) &&
				edge_clear(p, v, t.c, t.a - t.c, radius);
	}

	// On the extruded mesh the moving object is a sphere, with no
	// upright cylinder above it. Use both sides of the plane and the 3D
	// edge half-spaces, which remain valid on vertical prism sides.
	static bool sphere_clear(const Face &t, const Point &p, const Point &q, real_t radius) {
		const real_t d0 = (p - t.a).dot(t.normal), d1 = (q - t.a).dot(t.normal);
		if (std::min(d0, d1) >= radius || std::max(d0, d1) <= -radius) return true;
		auto inside = [&](const Point &s) {
			return (s - t.a).cross(t.b - t.a).dot(t.normal) >= 0 &&
					(s - t.b).cross(t.c - t.b).dot(t.normal) >= 0 &&
					(s - t.c).cross(t.a - t.c).dot(t.normal) >= 0;
		};
		if ((std::abs(d0) < radius && inside(p)) || (std::abs(d1) < radius && inside(q))) return false;
		const Point v = q - p;
		if (d0*d1 < 0 && inside(p + v*(d0/(d0 - d1)))) return false;
		return edge_clear(p, v, t.a, t.b - t.a, radius) && edge_clear(p, v, t.b, t.c - t.b, radius) &&
				edge_clear(p, v, t.c, t.a - t.c, radius);
	}

	// Cull only if the entire projected swept disk stays off a triangle
	// across a separating edge. Degenerate faces are never used as floors.
	static bool outside(const Point &a, const Point &b, const Point &p, const Point &q, real_t r) {
		const Point edge = b - a;
		const real_t d = std::max(side(edge, p - a), side(edge, q - a));
		return d < 0 && d*d > r*r*horizontal_sq(edge);
	}

	static bool misses(const Face &t, const Point &p, const Point &q, real_t contact) {
		const real_t r = contact + .00025f;
		return outside(t.a, t.b, p, q, r) || outside(t.b, t.c, p, q, r) || outside(t.c, t.a, p, q, r);
	}

public:
	enum Code { OK, INVALID, GAP, SLOPE, UNSEATED, CREASE, SWEEP, STALE, DISPLACED, COUNT };
	enum Detail { NONE, INPUT_SLOPE, FACE_SLOPE, END_SLOPE, SEAT_HEIGHT, SEAT_NORMAL,
		TIE, TURN, RISE, TANGENT, CAPACITY, BLOCKED, GRADE, DETAILS };
	struct Hit {
		Code code = INVALID;
		Point point{}, normal{};
		Detail detail = NONE;
	};

	bool set(const PackedVector3Array &faces, bool march = true) {
		*this = SandMesh{};
		if (build(faces, march)) return true;
		*this = SandMesh{};
		return false;
	}

	int64_t count() const { return int64_t(triangles.size()); }
	int64_t bytes() const {
		return int64_t(triangles.capacity() * sizeof(Triangle) + floor_masks.capacity() * sizeof(FloorMask) +
				floor_top.capacity() * sizeof(real_t) +
				(offsets.capacity() + indices.capacity()) * sizeof(uint32_t));
	}

	// The march fixture has only open sand. Evaluate the same lower sphere
	// as step(), including support across an edge, without a Jolt actor.
	bool march_floor(Point &at, Point &normal) const {
		if (floor_masks.empty() || !at.is_finite() || std::abs(at.x) > 1e5f || std::abs(at.z) > 1e5f) return false;
		const int x = tile(at.x) - x0, z = tile(at.z) - z0;
		if (x < 0 || x >= nx || z < 0 || z >= nz) return false;
		const size_t cell = size_t(z) * nx + x;
		const real_t r = STANDARD.x + MARGIN;
		const unsigned column = unsigned(int(std::floor(at.x * 2.f))) & 3u;
		const unsigned row = unsigned(int(std::floor(at.z * 2.f))) & 3u;
		const uint32_t begin = offsets[cell], limit = offsets[cell+1];
		auto search = [&](real_t reach) {
			Contact support;
			for (uint32_t j = begin; j < limit; ) {
				const uint32_t base = j & ~63u;
				const FloorMask &m = floor_masks[base >> 6];
				uint64_t mask = m.x[column] & m.z[row] & (~uint64_t(0) << (j - base));
				if (limit < base + 64) mask &= (uint64_t(1) << (limit - base)) - 1;
				for (; mask; mask &= mask - 1) {
					const Triangle &t = triangles[indices[base + first_bit(mask)] & INDEX];
					if (t.x0 > at.x + reach || t.x1 < at.x - reach || t.z0 > at.z + reach || t.z1 < at.z - reach) continue;
					support.triangle(t, at, r);
				}
				j = base + 64;
			}
			return support;
		};
		// A contact at height H on a sphere of radius r projects at
		// most sqrt(r^2 - (H-top)^2) from its centre if H > top.
		// Use a tentative centre height, never the walker's old support.
		// Every retained face still uses the original r and source order.
		const real_t bottom = STANDARD.z - (STANDARD.y * .5f - STANDARD.x);
		const real_t height = at.y + bottom - .012f;
		const real_t rise = height - floor_top[cell] - .006f;
		real_t reach = r;
		if (rise > .1f && rise < r) {
			// A gentle face's interior tangency lies within .105 m.
			// The larger minimum and the height allowance also cover
			// coordinate rounding at the ends of the regular grid.
			reach = std::sqrt(MAX(.125f*.125f,r*r - rise*rise));
		}
		Contact support = search(reach);
		if (reach < r && support.y < height) support = search(r);
		const Point contact = support.direction();
		if (support.y < -1.e9f || !contact.is_finite()) return false;
		at.y = support.y - (STANDARD.z - (STANDARD.y * .5f - STANDARD.x));
		normal = contact;
		return true;
	}

	Hit step(const Point &at, Point motion, const Point &up, const Vector4 &shape, real_t yaw) const {
		if (indices.empty() || !at.is_finite() || !motion.is_finite() || !up.is_finite() ||
				std::abs(at.x) > 1e5f || std::abs(at.z) > 1e5f || std::abs(at.y) > 1e5f ||
				std::abs(up.length_squared() - 1) > .0001f || motion.y != 0 ||
				motion.length_squared() > (at.z > 220 ? .18*.18 : .01) ||
				!shape.is_finite() || !std::isfinite(yaw) || shape.x <= 0 ||
				shape.y < 2 * shape.x || shape.y > 6 || shape.z <= 0 || shape.z > 3) return {INVALID};
		// Keep a margin to the 45-degree walkable limit. On the extra
		// grades require nearly identical normals and a tighter plane test.
		const real_t limit = shape == STANDARD ? .75f : MIN_UP;
		if (up.y < limit) return {SLOPE, {}, {}, INPUT_SLOPE};
		const int x = tile(at.x) - x0, z = tile(at.z) - z0;
		if (x < 0 || x >= nx || z < 0 || z >= nz) return {GAP};
		if (motion.dot(up) < 0) {
			motion = Point(0, 1, 0).cross(motion).cross(up).normalized() * motion.slide(up).length();
			motion.y = 0;
		}
		const Point end = at + motion;
		if (shape.w != 0) return longitudinal(at, end, up, shape, yaw);
		if (shape.x > .64f) return {INVALID}; // exceeds single-cell padding
		const real_t contact = shape.x + MARGIN;
		const real_t left = std::min(at.x, end.x) - contact, right = std::max(at.x, end.x) + contact;
		const real_t back = std::min(at.z, end.z) - contact, front = std::max(at.z, end.z) + contact;
		const size_t cell = size_t(z) * nx + x;
		std::array<uint32_t, 48> local;
		size_t n = 0;
		Coverage covered;
		Contact start, finish;
		for (uint32_t j = offsets[cell]; j < offsets[cell + 1]; ++j) {
			const uint32_t index = indices[j] & INDEX;
			const Triangle &t = triangles[index];
			if (t.x0 > right || t.x1 < left || t.z0 > front || t.z1 < back) continue;
			if (t.normal.y <= 0) return {SLOPE, {}, {}, FACE_SLOPE};
			if (misses(t, at, end, contact)) continue;
			// Retain steep adjacent faces in the support envelope AND sweep.
			if (t.normal.y < .25f) return {SLOPE, {}, {}, FACE_SLOPE};
			if (n == local.size()) return {SWEEP, {}, {}, CAPACITY};
			local[n++] = index;
			covered.add(t, at, end);
			start.triangle(t, at, contact);
			finish.triangle(t, end, contact);
		}
		if (!covered.complete()) return {GAP};
		const real_t bottom = shape.z - (shape.y * .5f - shape.x);
		const Hit hit = resolve(at, end, up, start, finish, bottom, limit);
		if (hit.code != OK) return hit;
		const Point p = at + Point(0, bottom, 0), q(end.x, finish.y, end.z);
		for (size_t i = 0; i < n; ++i) {
			if (!clear(triangles[local[i]], p, q, shape.x)) return {SWEEP, {}, {}, BLOCKED};
		}
		return hit;
	}

private:
	static Hit resolve(const Point &at, Point end, const Point &up, const Contact &start,
			const Contact &finish, real_t bottom, real_t limit) {
		if (start.y < -1.e9f || finish.y < -1.e9f) return {GAP};
		// Check the highest support at BOTH ends. In particular an already
		// buried body in Wadi must never continue on a lower surface, even
		// if the previous normal and the proposed displacement agree.
		const real_t error = std::abs(start.y - (at.y + bottom));
		if (error > .02f) return {DISPLACED};
		if (error >= .0035f) return {UNSEATED, {}, {}, SEAT_HEIGHT};
		const Point from = start.direction(), to = finish.direction();
		const bool grade = up.y < MIN_UP || from.y < MIN_UP || to.y < MIN_UP;
		const double alignment = grade ? .99995 : .995;
		if (start.ambiguous || from.y < limit || from.dot(up) < alignment)
			return {UNSEATED, {}, {}, SEAT_NORMAL};
		if (to.y < limit) return {SLOPE, {}, {}, END_SLOPE};
		end.y = finish.y - bottom;
		const Point travel = end - at;
		if (finish.ambiguous) return {CREASE, {}, {}, TIE};
		if (to.dot(up) < alignment || from.dot(to) < alignment)
			return {CREASE, {}, {}, TURN};
		if (std::abs(travel.y) >= .075) return {CREASE, {}, {}, RISE};
		if (std::abs(travel.dot(up)) >= (grade ? .0035 : .005)) return {CREASE, {}, {}, TANGENT};
		return {OK, end, to, grade ? GRADE : NONE};
	}

	// Sweeping a horizontal capsule over a triangle is equivalent to
	// sweeping a sphere over that triangle extruded along the capsule axis.
	// Use every upward face of the prism, including the side strips. Testing
	// just the two tips would miss a ridge under the middle of the body.
	Hit longitudinal(const Point &at, const Point &end, const Point &up,
			const Vector4 &shape, real_t yaw) const {
		const real_t half = shape.y * .5f - shape.x;
		if (shape.x > 2 || half <= 0 || std::abs(shape.w) > half) return {INVALID};
		const Point z_axis(std::sin(yaw), 0, std::cos(yaw));
		const Point centre = z_axis * shape.w, axis = z_axis * half;
		const real_t contact = shape.x + MARGIN;
		const Point extent = axis.abs() + Point(contact, 0, contact);
		const Point lo = at.min(end) + centre - extent, hi = at.max(end) + centre + extent;
		// A wide shape can leave the initial cell's padding. Each source
		// triangle is processed in its first overlapping cell, once.
		const int l = std::max(0, tile(lo.x) - x0), r = std::min(nx - 1, tile(hi.x) - x0);
		const int b = std::max(0, tile(lo.z) - z0), f = std::min(nz - 1, tile(hi.z) - z0);
		const Point origin(at.x, 0, at.z);
		const Point p = at - origin + centre, q = end - origin + centre;
		Coverage middle, nose, tail;
		Contact start, finish;
		std::array<Face, 160> faces;
		size_t count = 0;
		auto include = [&](const Face &face) {
			const bool steep = face.normal.y < .25f;
			if (!steep && misses(face, p, q, contact)) return true;
			if (count == faces.size()) return false;
			faces[count++] = face;
			if (steep) {
				start.steep_side(face, p, contact);
				finish.steep_side(face, q, contact);
			} else {
				start.triangle(face, p, contact);
				finish.triangle(face, q, contact);
			}
			return true;
		};
		for (int z = b; z <= f; ++z) {
			for (int x = l; x <= r; ++x) {
				const size_t cell = size_t(z) * nx + x;
				const uint32_t first = (x > l ? FIRST_X : 0u) | (z > b ? FIRST_Z : 0u);
				for (uint32_t j = offsets[cell]; j < offsets[cell + 1]; ++j) {
					const uint32_t entry = indices[j];
					if ((entry & first) != first) continue;
					const Triangle &t = triangles[entry & INDEX];
					if (t.x0 > hi.x || t.x1 < lo.x || t.z0 > hi.z || t.z1 < lo.z) continue;
					if (t.normal.y < .25f) return {SLOPE, {}, {}, FACE_SLOPE};
					middle.add(t, at + centre, end + centre);
					nose.add(t, at + (centre - axis), end + (centre - axis));
					tail.add(t, at + (centre + axis), end + (centre + axis));
					// Local coordinates keep thin projected strips accurate in
					// the distant lanes. Only the upper translated cap is visible.
					const Point a = t.a - origin, b0 = t.b - origin, c = t.c - origin;
					const Point o = t.normal.dot(axis) >= 0 ? axis : -axis;
					auto strip = [&](const Point &u, const Point &v) {
						const Point cross = o.cross(v - u);
						if (cross.y <= 0) return true;
						const Point normal = cross.normalized();
						return include({u - o, v - o, v + o, normal}) &&
								include({u - o, v + o, u + o, normal});
					};
					if (!include({a + o, b0 + o, c + o, t.normal}) ||
							!strip(a, b0) || !strip(b0, c) || !strip(c, a))
						return {SWEEP, {}, {}, CAPACITY};
				}
			}
		}
		if (!middle.complete() || !nose.complete() || !tail.complete()) return {GAP};
		const Hit hit = resolve(at, end, up, start, finish, shape.z, MIN_UP);
		if (hit.code != OK) return hit;
		const Point first(p.x, p.y + shape.z, p.z), last(q.x, finish.y, q.z);
		for (size_t i = 0; i < count; ++i) {
			if (!sphere_clear(faces[i], first, last, shape.x)) return {SWEEP, {}, {}, BLOCKED};
		}
		return hit;
	}
};
} // namespace

class AsterGroundSpacing : public RefCounted {
	GDCLASS(AsterGroundSpacing, RefCounted);

	struct Member {
		int64_t id;
		int32_t next, x, z;
		bool tank;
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
		Vector4 capsule;
		real_t yaw = 0;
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
	std::vector<int32_t> table;
	double width = 2.0, spacing = 1.68, heavy = 3.0;
	int64_t revision = 0;
	struct Stats {
		int64_t grids = 0, queries = 0, visits = 0, accepted = 0, stale = 0;
		int64_t copy_bytes = 0, copy_ns = 0, grid_ns = 0, solve_ns = 0;
		int64_t prepared = 0, reused = 0, replanned = 0, plan_ns = 0;
		int64_t batches = 0, parallel_batches = 0, wait_ns = 0, steering_reused = 0;
		int64_t sand_queries = 0, sand_prepared = 0, sand_reused = 0, sand_live = 0, sand_ns = 0;
		std::array<int64_t, SandMesh::COUNT> sand_codes{};
		struct ShapeCounts {
			std::array<int64_t, SandMesh::COUNT> codes{};
			std::array<int64_t, SandMesh::DETAILS> details{};
		};
		std::array<ShapeCounts, 3> shape_counts{};
	} stats;
	bool profile = false;
	using Clock = std::chrono::steady_clock;

	static int64_t elapsed_ns(Clock::time_point start) {
		return std::chrono::duration_cast<std::chrono::nanoseconds>(Clock::now() - start).count();
	}

	// Consecutive z buckets are neighbours in the query loop. Keep the
	// grid coordinates from rebuild(), not the live position. Wraps must
	// never move an actor into a different list between grid updates.
	static uint32_t bucket(int32_t x, int32_t z) {
		return ((uint32_t(x) & 127) << 7) | (uint32_t(z) & 127);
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
				const int32_t cx = x + dx, cz = z + dz;
				for (int32_t i = table[bucket(cx, cz)]; i >= 0; i = members[i].next) {
					if (members[i].x == cx && members[i].z == cz) visit(i);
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
			if (p.squared < p.arrival || !active ||
					p.hit.code != SandMesh::OK || p.hit.point != at) continue;
			p.gait = p.direction;
			if (p.weight > 0) {
				Counts count;
				const Vector3 adjusted = spacing_from(snapshot.data(), p.id, members[i].tank, at, p.direction, count, &p);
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
			p.hit = sand.step(at, p.motion, p.up, p.capsule, p.yaw);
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
		ClassDB::bind_method(D_METHOD("sand_step", "slot", "id", "at", "motion", "up", "generation", "speed", "delta",
						"capsule", "yaw"), &AsterGroundSpacing::sand_step, DEFVAL(0.), DEFVAL(0.), DEFVAL(STANDARD), DEFVAL(0.));
		ClassDB::bind_method(D_METHOD("prepare_walks", "points", "epoch"), &AsterGroundSpacing::prepare_walks);
		ClassDB::bind_method(D_METHOD("walk", "points", "epoch", "slot", "id", "at", "goal", "arrival"), &AsterGroundSpacing::walk);
		ClassDB::bind_method(D_METHOD("walk_body", "points", "epoch", "slot", "body", "at", "goal", "arrival",
				"speed", "delta", "up", "generation", "clearance"), &AsterGroundSpacing::walk_body);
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
			const bool tank = classes[i] != 0;
			if (plans[i].id != identities[i] || members[i].tank != tank || plans[i].generation < 0)
				plans[i] = Plan{};
			members[i] = {identities[i], -1, 0, 0, tank};
			plans[i].predicted = false;
			plans[i].prepared = false;
		}
		// Copy only immutable metadata. Subsequent queries borrow current
		// positions, including changes made earlier in the very same tick.
		stats.copy_bytes += count * (sizeof(int64_t) + sizeof(uint8_t));
		const Clock::time_point copied = profile ? Clock::now() : Clock::time_point{};
		table.assign(128 * 128, -1);
		const Vector3 *p = points.ptr();
		// Prepending in reverse order preserves the original slot order
		// even when two distant cells share a bucket.
		for (int32_t i = int32_t(count) - 1; i >= 0; --i) {
			Member &m = members[i];
			if (!m.id || !std::isfinite(p[i].x) || !std::isfinite(p[i].z)) continue;
			m.x = cell(p[i].x);
			m.z = cell(p[i].z);
			int32_t &head = table[bucket(m.x, m.z)];
			m.next = head;
			head = i;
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
		const bool valid = sand.set(faces, false);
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
				const Vector3 adjusted = steer(points, epoch, id, valid && members[slot].tank, at, gait);
				gait = gait.lerp(adjusted, real_t(p.weight));
			}
		}
		p.prepared = false;
		return Basis(p.direction, gait, Vector3(p.squared, p.distance, 0));
	}

	// The caller owns eligibility and live non-sand clearance. x and y
	// are the destination and normal only when z.x == 1. No scene writes.
	Basis sand_step(int64_t slot, int64_t id, const Vector3 &at, const Vector3 &motion,
			const Vector3 &up, int64_t generation, double speed, double delta, const Vector4 &capsule, double yaw) {
		const auto start = profile ? Clock::now() : Clock::time_point{};
		SandMesh::Hit hit{SandMesh::STALE};
		if (slot >= 0 && size_t(slot) < members.size() && id && members[slot].id == id &&
				generation > 0 && (!members[slot].tank || capsule.w != 0)) {
			Plan &p = plans[slot];
			if (!p.generation || p.generation == generation) {
				p.generation = generation;
				if (p.predicted && p.id == id && p.at == at && p.motion == motion && p.up == up &&
						p.speed == speed && p.delta == delta && p.capsule == capsule && p.yaw == real_t(yaw)) {
					hit = p.hit;
					++stats.sand_reused;
				} else {
					hit = sand.step(at, motion, up, capsule, real_t(yaw));
					++stats.sand_live;
				}
			} else {
				// A refused request cannot register a new generation. Quarantine
				// this slot until the next authoritative membership snapshot.
				p.generation = -1;
			}
			p.predicted = false;
			p.active = p.id == id && p.at == at && hit.code == SandMesh::OK;
			p.speed = speed;
			p.delta = delta;
			p.capsule = capsule;
			p.yaw = real_t(yaw);
			p.hit = hit;
		}
		++stats.sand_codes[hit.code];
		++stats.sand_queries;
		if (profile) {
			auto &group = stats.shape_counts[capsule.w != 0 ? 2 : (capsule == STANDARD ? 0 : 1)];
			++group.codes[hit.code];
			++group.details[hit.detail];
			stats.sand_ns += elapsed_ns(start);
		}
		// The legacy probe covers one standard upright capsule at its
		// destination. Never use it to bypass a failed sweep, missing
		// floor or invalidated body. Full Jolt starts at the original pose.
		const bool full = hit.code != SandMesh::OK && (capsule != STANDARD ||
				(hit.code != SandMesh::UNSEATED && hit.code != SandMesh::CREASE));
		return Basis(hit.code == SandMesh::OK ? hit.point : at, hit.normal,
				Vector3(hit.code == SandMesh::OK ? 1 : 0, full ? 1 : 0, 0));
	}

	// Only the scene thread enters this method. The script selects a stable
	// standard walker. Never retain a body, a query or a live array pointer.
	// On refusal return the ORIGINAL walk with its disposition in Z.z.
	Basis walk_body(PackedVector3Array points, int64_t epoch, int64_t slot, CharacterBody3D *body,
			const Vector3 &at, const Vector3 &goal, double arrival, double speed, double delta,
			const Vector3 &up, int64_t generation, const Ref<PhysicsShapeQueryParameters3D> &clearance) {
		enum Outcome { UNAVAILABLE = -4, OBSTACLE, FULL, PROBE, ORDINARY, APPLIED };
		OS *os = OS::get_singleton();
		if (!body || !os || os->get_thread_caller_id() != os->get_main_thread_id())
			return Basis(Vector3(), Vector3(), Vector3(0, 0, UNAVAILABLE));
		const int64_t id = int64_t(body->get_instance_id());
		Basis plan = walk(points, epoch, slot, id, at, goal, arrival);
		const Vector3 range = plan.get_column(2);
		if (range.x < arrival) return plan;
		auto refuse = [&](Outcome outcome) {
			plan[2][2] = real_t(outcome);
			return plan;
		};
		auto live = [&] {
			return epoch == revision && size_t(points.size()) == members.size() &&
					slot >= 0 && size_t(slot) < members.size() && members[slot].id == id &&
					!members[slot].tank && points.ptr()[slot] == at;
		};
		if (!live() || !body->is_inside_tree() || clearance.is_null() || !(delta > 0 && delta <= .017) ||
				!body->is_on_floor_only() || body->get_velocity().y != 0 || body->get_floor_max_angle() < .7853 ||
				body->get_collision_mask() != clearance->get_collision_mask()) return refuse(UNAVAILABLE);
		const Transform3D before = body->get_global_transform();
		if (before.origin != at) return refuse(UNAVAILABLE);
		const Vector3 vertical(0, 1, 0);
		// If scale or margin disqualifies native support, the original
		// standard-body route can still use its vertical Jolt probe.
		if (!Math::is_equal_approx(double(body->get_safe_margin()), .001) ||
				!before.basis.get_column(1).is_equal_approx(vertical) ||
				before.basis.get_scale().distance_squared_to(Vector3(1, 1, 1)) > .00025 * .00025) return plan;

		const double now = std::min(speed, double(range.y) / delta);
		const Vector3 gait = plan.get_column(1);
		const Vector3 velocity(real_t(gait.x * now), 0, real_t(gait.z * now));
		if (velocity.length_squared() < .25f) return refuse(UNAVAILABLE);
		const Basis hit = sand_step(slot, id, at, velocity * real_t(delta), up, generation, now, delta, STANDARD, 0.);
		const Vector3 code = hit.get_column(2);
		if (code.x != 1) return refuse(code.y == 1 ? FULL : PROBE);
		const Vector3 point = hit.get_column(0);
		const Ref<World3D> world = body->get_world_3d();
		PhysicsDirectSpaceState3D *space = world.is_valid() ? world->get_direct_space_state() : nullptr;
		if (!space) return refuse(FULL);
		clearance->set_transform(Transform3D(Basis(), (at + point) * .5f + vertical * STANDARD.z));
		if (!space->intersect_shape(clearance, 1).is_empty()) return refuse(OBSTACLE);
		if ((at.z > 220 && (point - at).dot(plan.get_column(0)) < now * delta * .38) ||
				!live() || plans[slot].generation != generation || body->get_global_transform() != before)
			return refuse(FULL);

		const real_t yaw = real_t(UtilityFunctions::rotate_toward(body->get_rotation().y,
				Math::atan2(-double(gait.x), -double(gait.z)), 10. * delta));
		// Release the ptrcall copy before the transform notification
		// writes this slot in the shared live array.
		points = PackedVector3Array();
		body->set_velocity(velocity);
		body->set_global_transform(Transform3D(Basis(vertical, yaw), point));
		const Vector3 end = body->get_global_position();
		Vector3 step = end - at;
		step.y = 0;
		return Basis(hit.get_column(1), end, Vector3(step.length(), 0, APPLIED));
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
		if (profile) {
			static constexpr const char *profiles[] = {"standard", "upright", "longitudinal"};
			static constexpr const char *details[] = {"none", "input_slope", "face_slope", "end_slope",
				"seat_height", "seat_normal", "tie", "turn", "rise", "tangent", "capacity", "blocked", "grade"};
			Dictionary groups;
			for (size_t j = 0; j < stats.shape_counts.size(); ++j) {
				const auto &group = stats.shape_counts[j];
				Dictionary counts;
				for (size_t k = 0; k < group.codes.size(); ++k) counts[names[k]] = group.codes[k];
				for (size_t k = 1; k < group.details.size(); ++k) counts[details[k]] = group.details[k];
				groups[profiles[j]] = counts;
			}
			result["sand_profiles"] = groups;
		}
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

#include "swarm_march.h"

void register_aster_order();

static void initialize_aster(ModuleInitializationLevel level) {
	if (level == MODULE_INITIALIZATION_LEVEL_SCENE) {
		GDREGISTER_CLASS(AsterGroundSpacing);
		GDREGISTER_CLASS(AsterSwarmMarch);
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
