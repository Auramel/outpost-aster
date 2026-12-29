// Shared by meshes with the same material, shadow mode and LOD policy.
// The physics thread owns the pose. Only the main thread touches MultiMesh.
	struct Page {
		Ref<MultiMesh> mesh;
		PackedFloat32Array data;
		AABB bounds;
		int visible = 0;
	};
	struct Stream {
		std::vector<Page> pages;
		int used = 0;
		bool casts = false;
	};
	std::vector<Stream> streams;
	std::vector<int> part_stream;
	std::vector<std::pair<int, int>> draw_order;
	int page_size = 0;

	static void bind_view() {
		ClassDB::bind_method(D_METHOD("view_setup", "pages", "parts", "casts", "capacity"), &AsterSwarmMarch::view_setup);
		ClassDB::bind_method(D_METHOD("render_parts", "camera", "frustum", "shadows"), &AsterSwarmMarch::render_parts);
	}

	bool view_setup(const Array &pages, const PackedInt32Array &parts, const PackedByteArray &casts, int capacity) {
		streams.clear();
		if (!samples || parts.size() != int(surfaces.size()) || capacity <= 0 || pages.size() != casts.size()) return false;
		part_stream.resize(parts.size());
		for (int i = 0; i < parts.size(); ++i) {
			if (parts[i] < 0 || parts[i] >= pages.size()) return false;
			part_stream[i] = parts[i];
		}
		page_size = capacity;
		streams.resize(pages.size());
		for (int j = 0; j < pages.size(); ++j) {
			Stream &stream = streams[j];
			stream.casts = casts[j];
			const Array groups = pages[j];
			stream.pages.resize(groups.size());
			for (int k = 0; k < groups.size(); ++k) {
				Page &p = stream.pages[k];
				p.mesh = groups[k];
				if (p.mesh.is_null() || p.mesh->get_instance_count() != capacity) return false;
				p.data.resize(capacity * 16);
			}
		}
		return true;
	}

	bool render_parts(Transform3D camera, const TypedArray<Plane> &frustum, bool shadows) {
		if (streams.empty() || !samples || part_stream.size() != surfaces.size()) return false;
		Vector3 normals[6], axes[6];
		real_t depths[6];
		const int planes = MIN(6, int(frustum.size()));
		for (int j = 0; j < planes; ++j) {
			const Plane plane = frustum[j];
			normals[j] = plane.normal;
			axes[j] = plane.normal.abs() * .5f;
			depths[j] = plane.d + .025f;
		}
		const Vector3 ahead = -camera.basis.get_column(2), right = camera.basis.get_column(0);
		draw_order.clear();
		draw_order.reserve(walkers.size());
		for (int i = 0; i < int(walkers.size()); ++i) {
			const Walker &w = walkers[i];
			if (w.detailed && w.fall_left <= 0) continue;
			const Vector3 at = (w.detailed ? w.corpse : points[i]) - camera.origin;
			const int band = int(std::floor(at.dot(ahead) * .5f));
			const int lateral = int(at.dot(right) * 4);
			draw_order.emplace_back(band * 8192 + (band % 2 ? lateral : -lateral), i);
		}
		std::sort(draw_order.begin(), draw_order.end());
		for (Stream &s : streams) s.used = 0;
		for (const auto &entry : draw_order) {
			const int i = entry.second;
			const Walker &w = walkers[i];
			const Transform3D root = root_pose(i);
			const Vector2 animation = clip(i);
			for (int j = 0; j < int(surfaces.size()); ++j) {
				const int organ = part_organs[j];
				if (organ >= 0 && (w.missing & (1ULL << organ))) continue;
				const Transform3D pose = root * local_pose(animation, j);
				const AABB bounds = pose.xform(surfaces[j].box);
				Stream &s = streams[part_stream[j]];
				// Off-screen casters can still affect an illuminated receiver.
				if (!s.casts || !shadows) {
					const Vector3 center = bounds.get_center();
					bool outside = false;
					for (int k = 0; k < planes; ++k) {
						if (normals[k].dot(center) <= depths[k] + axes[k].dot(bounds.size)) continue;
						outside = true;
						break;
					}
					if (outside) continue;
				}
				const int page = s.used / page_size, index = s.used % page_size;
				if (page >= int(s.pages.size())) return false;
				Page &p = s.pages[page];
				if (index) p.bounds.merge_with(bounds);
				else p.bounds = bounds;
				float *row = p.data.ptrw() + 16 * index;
				for (int r = 0; r < 3; ++r) {
					for (int c = 0; c < 3; ++c) *row++ = pose.basis[r][c];
					*row++ = pose.origin[r];
				}
				// COLOR carries winding and heat without a per-vertex pose fetch.
				*row++ = pose.basis.determinant() < 0 ? 1.f : 0.f;
				*row++ = w.fall_left > 0 ? 0.f : 1.f;
				*row++ = 0.f;
				*row = 1.f;
				++s.used;
			}
		}
		for (Stream &s : streams) {
			int left = s.used;
			for (Page &p : s.pages) {
				const int n = MIN(left, page_size);
				if (n > 0) {
					p.mesh->set_custom_aabb(p.bounds);
					p.mesh->set_buffer(p.data);
					left -= n;
				}
				if (p.visible != n) {
					p.mesh->set_visible_instance_count(n);
					p.visible = n;
				}
			}
		}
		return true;
	}
