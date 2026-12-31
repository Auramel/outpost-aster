// Inside AsterSwarmMarch. Work on one exact imported LOD at a time.
// The index order is Godot's clockwise winding. Seams are welded by exact
// positions, never by distance. No topology change reaches the GPU or rays.
	struct Facet {
		Vector3 normal;
		real_t plane = 0, reject = -2;
		int vertex[3];
		bool uncertain = false;
	};
	struct Skin {
		AABB bounds;
		Vector3 kernel;
		bool started = false, uncertain = false;
	};
	struct Seam {
		uint32_t key;
		int face;
		bool forward;
	};

	static int shell_root(std::vector<int> &links, int i) {
		while (links[i] != i) {
			links[i] = links[links[i]];
			i = links[i];
		}
		return i;
	}

	// A back face of a two-sided surface is not necessarily hidden. Only
	// reduce a complete, outward-oriented component with a strict interior
	// kernel. Every edge must be paired exactly once in the opposite order,
	// and all faces must see the SAME interior point on their negative side.
	// This is stronger than positive signed volume. Concave or open pieces
	// that fail the certificate are copied verbatim, including degenerates.
	static void certify_skin(const PackedVector3Array &vertices, std::vector<Facet> &faces) {
		const Vector3 *v = vertices.ptr();
		const int n = int(faces.size());
		std::vector<int> sorted(vertices.size()), weld(vertices.size()), roots(n);
		for (int j = 0; j < vertices.size(); ++j) sorted[j] = j;
		std::sort(sorted.begin(), sorted.end(), [v](int a, int b) { return v[a] < v[b]; });
		int last = -1;
		for (int j : sorted) {
			if (last < 0 || v[j] != v[last]) last = j;
			weld[j] = last;
		}
		std::vector<Seam> edges;
		edges.reserve(3 * n);
		for (int j = 0; j < n; ++j) {
			roots[j] = j;
			for (int k = 0; k < 3; ++k) {
				const uint32_t a = weld[faces[j].vertex[k]], b = weld[faces[j].vertex[(k+1)%3]];
				edges.push_back({(MIN(a,b) << 16) | MAX(a,b), j, a < b});
			}
		}
		std::sort(edges.begin(), edges.end(), [](const Seam &a, const Seam &b) { return a.key < b.key; });
		for (size_t first = 0; first < edges.size();) {
			size_t end = first + 1;
			while (end < edges.size() && edges[end].key == edges[first].key) ++end;
			if (end - first != 2 || edges[first].forward == edges[first+1].forward) {
				for (size_t k = first; k < end; ++k) faces[edges[k].face].uncertain = true;
			} else {
				const int a = shell_root(roots, edges[first].face);
				const int b = shell_root(roots, edges[first+1].face);
				roots[MAX(a,b)] = MIN(a,b);
			}
			first = end;
		}
		std::vector<Skin> parts(n);
		for (int j = 0; j < n; ++j) {
			roots[j] = shell_root(roots, j);
			Skin &part = parts[roots[j]];
			const Facet &f = faces[j];
			if (!part.started) {
				part.started = true;
				part.bounds.position = v[f.vertex[0]];
			}
			for (int index : f.vertex) part.bounds.expand_to(v[index]);
			part.uncertain |= f.uncertain;
		}
		for (Skin &part : parts) part.kernel = part.bounds.get_center();
		// Project a trial point into the common interior of the half-spaces.
		// Only the final independent verification authorizes any culling.
		constexpr real_t margin = .00001f;
		for (int pass = 0; pass < 6; ++pass) {
			bool adjusted = false;
			for (int j = 0; j < n; ++j) {
				Skin &part = parts[roots[j]];
				if (part.uncertain) continue;
				const Facet &f = faces[j];
				const real_t error = f.normal.dot(part.kernel) - f.plane;
				if (error < -margin) continue;
				part.kernel -= f.normal * (error + 4 * margin);
				adjusted = true;
			}
			if (!adjusted) break;
		}
		for (int j = 0; j < n; ++j) {
			Skin &part = parts[roots[j]];
			const Facet &f = faces[j];
			if (!(f.normal.dot(part.kernel) < f.plane - margin)) part.uncertain = true;
		}
		for (int j = 0; j < n; ++j)
			if (parts[roots[j]].uncertain) faces[j].reject = -2.f;
	}

	std::vector<Vector3> views;
	std::vector<int> view_octants[8];
	Array facing_indices(const PackedVector3Array &vertices, const PackedByteArray &indices, bool two_sided = false) {
		if (indices.is_empty() || indices.size() % 6 || vertices.is_empty() || vertices.size() >= 65536) return Array();
		if (views.empty()) {
			for (int y = 0; y <= 1; ++y)
				for (int x = -1; x <= 1; ++x)
					for (int z = -1; z <= 1; ++z)
						if (x || y || z) views.push_back(Vector3(x, y, z).normalized());
			// A mismatched nonzero component caps the dot at sqrt(2/3),
			// below .92. Keep the original order where cones overlap.
			for (int octant = 0; octant < 8; ++octant) {
				for (int k = 0; k < int(views.size()); ++k) {
					const Vector3 &v = views[k];
					if ((octant & 1 ? v.x <= 0 : v.x >= 0) &&
							(octant & 2 ? v.y <= 0 : v.y >= 0) &&
							(octant & 4 ? v.z <= 0 : v.z >= 0))
						view_octants[octant].push_back(k);
				}
			}
		}
		const Vector3 *v = vertices.ptr();
		for (int j = 0; j < vertices.size(); ++j) {
			if (!v[j].is_finite()) return Array();
			// The observer is at least ten local units away. It must lie
			// outside every component before using the closed-surface rule.
			if (two_sided && v[j].length_squared() >= 81.f) return Array();
		}
		const int count = indices.size() / 6;
		std::vector<Facet> faces(count);
		for (int j = 0; j < count; ++j) {
			Facet &f = faces[j];
			for (int k = 0; k < 3; ++k) {
				f.vertex[k] = indices.decode_u16(6*j + 2*k);
				if (f.vertex[k] >= vertices.size()) return Array();
			}
			const Vector3 at = v[f.vertex[0]];
			f.normal = (v[f.vertex[2]] - at).cross(v[f.vertex[1]] - at);
			if (!(f.normal.length_squared() > 1e-18f)) {
				f.uncertain = true;
				continue;
			}
			f.normal.normalize();
			f.plane = f.normal.dot(at);
			// For all rays within acos(.92) of the axis and all eye
			// distances >= 10, require n.eye < n.vertex. The extra angular
			// margin keeps grazing and numerically uncertain faces intact.
			const real_t cap = MIN(0.f, f.plane * .1f) - .003f;
			if (cap > -.92f) f.reject = .92f * cap - std::sqrt((1.f - cap*cap) * (1.f - .92f*.92f));
		}
		if (two_sided) certify_skin(vertices, faces);
		Array result;
		const uint8_t *input = indices.ptr();
		for (const Vector3 &axis : views) {
			PackedByteArray kept;
			kept.resize(indices.size());
			uint8_t *data = kept.ptrw();
			int size = 0;
			for (int j = 0; j < count; ++j) {
				if (faces[j].normal.dot(axis) < faces[j].reject) continue;
				std::copy_n(input + j * 6, 6, data + size);
				size += 6;
			}
			kept.resize(size);
			result.append(kept);
		}
		return result;
	}
