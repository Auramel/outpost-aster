// Offline calibration for the indexed meshes exported by lod_source.gd.
// c++ -std=c++17 -O3 lod_error.cpp -o lod_error
// ./lod_error < geometry.txt > errors.txt
// One row per nonzero LOD: mesh level triangles threshold upper lower.
// Distances refer to the untransformed mesh in local units.
#include <algorithm>
#include <cmath>
#include <iomanip>
#include <iostream>
#include <limits>
#include <sstream>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>

namespace {

struct Point {
	double x, y, z;

	double at(int axis) const { return axis == 0 ? x : (axis == 1 ? y : z); }
	Point operator-(Point p) const { return {x - p.x, y - p.y, z - p.z}; }
	Point operator+(Point p) const { return {x + p.x, y + p.y, z + p.z}; }
	Point operator*(double s) const { return {x * s, y * s, z * s}; }
	double dot(Point p) const { return x * p.x + y * p.y + z * p.z; }
	double length_squared() const { return dot(*this); }

	Point cross(Point p) const {
		return {y * p.z - z * p.y, z * p.x - x * p.z, x * p.y - y * p.x};
	}
};

struct Triangle {
	Point a, b, c;

	Point center() const { return (a + b + c) * (1.0 / 3.0); }

	static double edge_distance_squared(Point edge, Point offset) {
		const double t = std::clamp(edge.dot(offset) / std::max(1e-30, edge.length_squared()), 0.0, 1.0);
		return (offset - edge * t).length_squared();
	}

	double distance_squared(Point p) const {
		const Point ab = b - a, bc = c - b, ca = a - c;
		const Point normal = ab.cross(c - a);
		if (normal.length_squared() > 1e-28 && ab.cross(p - a).dot(normal) >= 0.0 &&
				bc.cross(p - b).dot(normal) >= 0.0 && ca.cross(p - c).dot(normal) >= 0.0) {
			const double d = normal.dot(p - a);
			return d * d / normal.length_squared();
		}
		// This also handles a triangle collapsed to a line or a point.
		return std::min({edge_distance_squared(ab, p - a), edge_distance_squared(bc, p - b),
				edge_distance_squared(ca, p - c)});
	}
};

struct TriangleTree {
	struct Node {
		Point low{1e9, 1e9, 1e9}, high{-1e9, -1e9, -1e9};
		int begin, end;
		int left = -1, right = -1;

		void include(Point p) {
			low = {std::min(p.x, low.x), std::min(p.y, low.y), std::min(p.z, low.z)};
			high = {std::max(p.x, high.x), std::max(p.y, high.y), std::max(p.z, high.z)};
		}

		double distance_squared(Point p) const {
			const Point below = low - p, above = p - high;
			return Point{std::max({0.0, below.x, above.x}), std::max({0.0, below.y, above.y}),
					std::max({0.0, below.z, above.z})}.length_squared();
		}
	};

	std::vector<Triangle> triangles;
	std::vector<Node> nodes;

	int build(int begin, int end) {
		Node node;
		node.begin = begin;
		node.end = end;
		for (int i = begin; i < end; ++i) {
			const Triangle &t = triangles[i];
			node.include(t.a);
			node.include(t.b);
			node.include(t.c);
		}
		const int id = static_cast<int>(nodes.size());
		nodes.push_back(node);
		if (end - begin > 6) {
			const Point span = node.high - node.low;
			int axis = span.x >= span.y ? 0 : 1;
			if (span.z > span.at(axis)) axis = 2;
			const int mid = begin + (end - begin) / 2;
			std::nth_element(triangles.begin() + begin, triangles.begin() + mid, triangles.begin() + end,
					[axis](const Triangle &a, const Triangle &b) {
						return a.center().at(axis) < b.center().at(axis);
					});
			node.left = build(begin, mid);
			node.right = build(mid, end);
			nodes[id] = node;
		}
		return id;
	}

	void nearest(Point p, int id, int &hit, double &best) const {
		const Node &node = nodes[id];
		if (node.distance_squared(p) >= best) return;
		if (node.left < 0) {
			for (int i = node.begin; i < node.end; ++i) {
				const double d = triangles[i].distance_squared(p);
				if (d < best) {
					best = d;
					hit = i;
				}
			}
			return;
		}
		int first = node.left, second = node.right;
		if (nodes[second].distance_squared(p) < nodes[first].distance_squared(p)) {
			std::swap(first, second);
		}
		nearest(p, first, hit, best);
		nearest(p, second, hit, best);
	}

	const Triangle &sample(Point p, double &lower) const {
		int hit = -1;
		double best = 1e30;
		nearest(p, 0, hit, best);
		if (hit < 0) throw std::runtime_error("nearest triangle outside supported distance range");
		lower = std::max(lower, best);
		return triangles[hit];
	}

	// Distance to a convex triangle is convex. Bounding all three corners
	// against ONE target face bounds the entire patch against the target mesh.
	// Subdivision tightens the estimate. Even at the depth limit we return
	// the corner bound, never just the sampled distance at the centroid.
	double upper_squared(const Triangle &t, double &lower, int depth) const {
		const Triangle &face = sample(t.center(), lower);
		const double worst = std::max({face.distance_squared(t.a), face.distance_squared(t.b),
				face.distance_squared(t.c)});
		if (depth == 0 || worst < lower * 1.12 + 0.00000225) return worst;

		const Point ab = (t.a + t.b) * 0.5, bc = (t.b + t.c) * 0.5, ca = (t.c + t.a) * 0.5;
		// The shared lower bound affects pruning. Keep the four visits ordered.
		return std::max({upper_squared({t.a, ab, ca}, lower, depth - 1),
				upper_squared({t.b, bc, ab}, lower, depth - 1),
				upper_squared({t.c, ca, bc}, lower, depth - 1),
				upper_squared({ab, bc, ca}, lower, depth - 1)});
	}

	double directed_squared(const TriangleTree &source, double &lower) const {
		// Seed the bound with the first corner of each face in tree order.
		for (const Triangle &t : source.triangles) sample(t.a, lower);
		double upper = 0.0;
		for (const Triangle &t : source.triangles) {
			upper = std::max(upper, upper_squared(t, lower, 7));
		}
		return upper;
	}
};

// The exporter writes one header, one line per vertex and one line per
// complete index buffer. Reject short rows before reading the next record.
void require_end(std::istringstream &row) {
	row >> std::ws;
	if (!row.eof()) throw std::runtime_error("unexpected trailing data");
}

std::istringstream read_row(std::size_t &line_number) {
	++line_number;
	std::string line;
	if (!std::getline(std::cin, line)) throw std::runtime_error("incomplete mesh");
	return std::istringstream(line);
}

void read_mesh(const std::string &header, std::size_t &line_number) {
	std::istringstream row(header);
	std::string name;
	int vertex_count, levels;
	if (!(row >> name >> vertex_count >> levels) || vertex_count < 1 || vertex_count >= 65536 || levels < 2) {
		throw std::runtime_error("expected a mesh name, 1..65535 vertices and at least two levels");
	}
	require_end(row);

	std::vector<Point> vertices(vertex_count);
	for (Point &p : vertices) {
		auto vertex = read_row(line_number);
		if (!(vertex >> p.x >> p.y >> p.z) || !std::isfinite(p.x) || !std::isfinite(p.y) ||
				!std::isfinite(p.z) || std::max({std::abs(p.x), std::abs(p.y), std::abs(p.z)}) >
						std::numeric_limits<float>::max()) {
			throw std::runtime_error("expected three finite coordinates in the imported float range");
		}
		require_end(vertex);
	}

	TriangleTree base;
	double previous = 0.0;
	for (int level = 0; level < levels; ++level) {
		auto indices = read_row(line_number);
		double threshold;
		int count;
		if (!(indices >> threshold >> count) || !std::isfinite(threshold) || count <= 0 ||
				(level == 0 ? threshold != 0.0 : threshold <= 0.0 || threshold < previous)) {
			throw std::runtime_error("invalid LOD threshold or triangle count");
		}
		previous = threshold;
		TriangleTree current;
		for (int i = 0; i < count; ++i) {
			int a, b, c;
			if (!(indices >> a >> b >> c) || a < 0 || a >= vertex_count || b < 0 || b >= vertex_count ||
					c < 0 || c >= vertex_count) {
				throw std::runtime_error("missing or out-of-range index in triangle " + std::to_string(i));
			}
			current.triangles.push_back({vertices[a], vertices[b], vertices[c]});
		}
		require_end(indices);
		current.build(0, count);
		if (level == 0) {
			base = std::move(current);
			continue;
		}

		// Bound both directed distances to level zero, in this order.
		// The lower bound is shared because we report their maximum.
		double lower = 0.0;
		const double forward = current.directed_squared(base, lower);
		const double reverse = base.directed_squared(current, lower);
		std::cout << name << ' ' << level << ' ' << count << ' ' << threshold << ' '
				<< std::sqrt(std::max(forward, reverse)) << ' ' << std::sqrt(lower) << std::endl;
		if (!std::cout) throw std::runtime_error("could not write LOD results");
	}
}

} // namespace

int main() {
	std::cout << std::setprecision(16);
	std::size_t line_number = 0;
	try {
		std::string header;
		while (std::getline(std::cin, header)) {
			++line_number;
			read_mesh(header, line_number);
		}
		if (std::cin.bad() || !std::cin.eof()) throw std::runtime_error("could not read input");
		if (!line_number) throw std::runtime_error("empty geometry input");
	} catch (const std::exception &error) {
		std::cerr << "lod_error: line " << line_number << ": " << error.what() << '\n';
		return 1;
	}
	return 0;
}
