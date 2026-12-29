// Shared by meshes with the same material, shadow mode and LOD policy.
// The physics thread owns the pose. Only the main thread touches MultiMesh.
	struct Page {
		Ref<MultiMesh> mesh;
		PackedFloat32Array data;
		AABB bounds;
		int visible = 0, count = 0, model = 0;
	};
	struct Stream {
		std::vector<Page> pages;
		std::vector<Ref<Resource>> models;
		std::vector<real_t> edges;
		std::vector<int> active;
		int stride = 1, used = 0, previous = 0;
		bool casts = false;
	};
	std::vector<Stream> streams;
	struct Visibility {
		int64_t generation = 0;
		bool close = false, shadows = true;
	};
	std::vector<Visibility> visibility;
	std::vector<std::pair<int, int>> draw_order;
	int page_size = 0;

	static void bind_view() {
		ClassDB::bind_method(D_METHOD("facing_indices", "vertices", "triangles"), &AsterSwarmMarch::facing_indices);
		ClassDB::bind_method(D_METHOD("view_lods", "stream", "meshes", "edges"), &AsterSwarmMarch::view_lods);
		ClassDB::bind_method(D_METHOD("view_setup", "pages", "parts", "casts", "capacity", "alternates"), &AsterSwarmMarch::view_setup, DEFVAL(PackedInt32Array()));
		ClassDB::bind_method(D_METHOD("render_parts", "camera", "frustum", "shadows", "pixel"), &AsterSwarmMarch::render_parts, DEFVAL(0.));
	}

	// Only single-sided R2 surfaces use these index subsets. The original
	// shadow mesh is independent of the viewing direction.
	std::vector<Vector3> views;
	Array facing_indices(const PackedVector3Array &vertices, const PackedByteArray &indices) {
		if (indices.is_empty() || indices.size() % 6 || vertices.size() >= 65536) return Array();
		if (views.empty()) {
			for (int y = 0; y <= 1; ++y)
				for (int x = -1; x <= 1; ++x)
					for (int z = -1; z <= 1; ++z)
						if (x || y || z) views.push_back(Vector3(x, y, z).normalized());
		}
		Array result;
		for (Vector3 axis : views) {
			PackedByteArray kept;
			kept.resize(indices.size());
			int count = 0;
			for (int i = 0; i < indices.size(); i += 6) {
				const int a = indices.decode_u16(i), b = indices.decode_u16(i + 2), c = indices.decode_u16(i + 4);
				if (MAX(a, MAX(b, c)) >= vertices.size()) return Array();
				const Vector3 v = vertices[a];
				const Vector3 n = (vertices[c] - v).cross(vertices[b] - v).normalized();
				// For an eye at least 10 units away within acos(.92) of the
				// axis, n.eye < -1 for this cone. Thus n.(eye-v) < 0.
				if (n.dot(axis) < -.5f && n.dot(v) >= -1.f) continue;
				for (int k = 0; k < 6; ++k) kept[count++] = indices[i + k];
			}
			kept.resize(count);
			result.append(kept);
		}
		return result;
	}

	bool view_lods(int stream, const Array &meshes, const PackedFloat32Array &edges) {
		if (stream < 0 || stream >= int(streams.size()) || edges.is_empty() || meshes.size() < 2) return false;
		Stream &s = streams[stream];
		const int stride = (meshes.size() - 1) / edges.size();
		if (meshes.size() != 1 + stride * edges.size() || (stride != 1 && stride != 1 + int(views.size()))) return false;
		std::vector<Ref<Resource>> models;
		for (int i = 0; i < meshes.size(); ++i) {
			Ref<Resource> model = meshes[i];
			if (model.is_null()) return false;
			models.push_back(model);
		}
		s.models.swap(models);
		s.stride = stride;
		s.edges.assign(edges.ptr(), edges.ptr() + edges.size());
		s.active.resize(s.models.size() + (s.casts ? s.edges.size() + 1 : 0));
		return true;
	}

	// Parts in ascending species order. A positive alternate selects a
	// distant non-caster, a negative one the double-sided interior finish.
	bool view_setup(const Array &pages, const PackedInt32Array &parts, const PackedByteArray &casts,
			int capacity, const PackedInt32Array &alternates) {
		streams.clear();
		visibility.clear();
		if (!samples || capacity <= 0 || pages.size() != casts.size() ||
				(!alternates.is_empty() && alternates.size() != parts.size())) return false;
		int offset = 0;
		for (Rig &r : rigs) {
			r.streams.resize(r.surfaces.size());
			r.distant.resize(r.surfaces.size());
			for (int j = 0; j < int(r.surfaces.size()); ++j, ++offset) {
				if (offset >= parts.size() || parts[offset] < 0 || parts[offset] >= pages.size()) return false;
				r.streams[j] = parts[offset];
				const int alt = alternates.is_empty() ? 0 : alternates[offset];
				if (alt > pages.size() || alt < -pages.size()) return false;
				r.distant[j] = alt;
			}
		}
		if (offset != parts.size()) return false;
		page_size = capacity;
		streams.resize(pages.size());
		for (int j = 0; j < pages.size(); ++j) {
			Stream &stream = streams[j];
			stream.casts = casts[j];
			stream.active.resize(1);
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

	// Match Forward+ in Godot 4.7.2. The distance is to the nearest
	// point of this posed AABB, before merging unrelated instances.
	int select_model(const Stream &s, const Transform3D &pose, const AABB &bounds,
			const Vector3 &camera, real_t pixel, bool outside, int &bucket) const {
		bucket = 0;
		if (pixel <= 0 || s.edges.empty()) return 0;
		const Vector3 delta = (bounds.get_center() - camera).abs() - bounds.size * .5f;
		const real_t distance = delta.max(Vector3()).length() * pixel;
		int lod = 0;
		while (lod < int(s.edges.size()) && s.edges[lod] <= distance) ++lod;
		int model = lod ? 1 + (lod - 1) * s.stride : 0;
		// Isolate off-camera casters. Their complete geometry still
		// reaches the engine for light and cascade culling.
		if (outside) {
			bucket = int(s.models.size()) + lod;
			return model;
		}
		if (lod && s.stride > 1 && pose.basis.determinant() > 0) {
			const Vector3 eye = pose.affine_inverse().xform(camera);
			if (eye.length_squared() >= 100.f) {
				const Vector3 ray = eye.normalized();
				for (int k = 0; k < int(views.size()); ++k) {
					if (views[k].dot(ray) < .92f) continue;
					model += k + 1;
					break;
				}
			}
		}
		bucket = model;
		return model;
	}

	bool render_parts(Transform3D camera, const TypedArray<Plane> &frustum, bool shadows, double pixel = 0.) {
		if (streams.empty() || !samples) return false;
		visibility.resize(walkers.size());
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
			if (w.buried || (!ids[i] && w.fall_left <= 0)) continue;
			const Vector3 at = (w.detailed ? w.corpse : points[i]) - camera.origin;
			const int band = int(std::floor(at.dot(ahead) * .5f));
			const int lateral = int(at.dot(right) * 4);
			draw_order.emplace_back(band * 8192 + (band % 2 ? lateral : -lateral), i);
		}
		std::sort(draw_order.begin(), draw_order.end());
		for (Stream &s : streams) {
			s.previous = s.used;
			s.used = 0;
			std::fill(s.active.begin(), s.active.end(), -1);
		}
		for (const auto &entry : draw_order) {
			const int i = entry.second;
			const Walker &w = walkers[i];
			const Transform3D root = root_pose(i);
			const Vector2 animation = clip(i);
			const Rig &rig = rig_for(i);
			if (rig.streams.empty()) return false;
			Visibility &v = visibility[i];
			if (w.kind != K_RIPPER) {
				if (ids[i] && ids[i] != v.generation) v = Visibility{ids[i]};
				const real_t distance = camera.origin.distance_squared_to(root.origin);
				v.close = distance < (v.close ? 49.f : 36.f);
				const real_t limit = v.shadows ? 16.75f : 15.25f;
				v.shadows = distance <= limit * limit;
			}
			for (int j = 0; j < int(rig.surfaces.size()); ++j) {
				if (!part_visible(i, j)) continue;
				const Transform3D pose = root * local_pose(i, animation, j);
				const AABB bounds = pose.xform(rig.surfaces[j].box);
				const int alt = rig.distant[j];
				const int stream = alt > 0 && !v.shadows ? alt - 1 : (alt < 0 && v.close ? -alt - 1 : rig.streams[j]);
				Stream &s = streams[stream];
				const Vector3 center = bounds.get_center();
				bool outside = false;
				for (int k = 0; k < planes; ++k) {
					if (normals[k].dot(center) <= depths[k] + axes[k].dot(bounds.size)) continue;
					outside = true;
					break;
				}
				if (outside && (!s.casts || !shadows)) continue;
				int bucket;
				const int model = select_model(s, pose, bounds, camera.origin, pixel, outside, bucket);
				int &cursor = s.active[bucket];
				if (cursor < 0 || s.pages[cursor].count == page_size) {
					if (s.used >= int(s.pages.size())) return false;
					cursor = s.used++;
					Page &p = s.pages[cursor];
					p.count = 0;
					if (p.model != model) {
						p.mesh->set("mesh", s.models[model]);
						p.model = model;
					}
				}
				Page &p = s.pages[cursor];
				const int index = p.count++;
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
			}
		}
		for (Stream &s : streams) {
			for (int page = 0; page < MAX(s.previous, s.used); ++page) {
				Page &p = s.pages[page];
				const int n = page < s.used ? p.count : 0;
				if (n > 0) {
					p.mesh->set_custom_aabb(p.bounds);
					p.mesh->set_buffer(p.data);
				}
				if (p.visible != n) {
					p.mesh->set_visible_instance_count(n);
					p.visible = n;
				}
			}
		}
		return true;
	}
