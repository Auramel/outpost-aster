// Shared by meshes with the same material, shadow mode and LOD policy.
// The physics thread owns the pose. Only the main thread touches MultiMesh.
	struct Translucent {
		real_t depth;
		std::array<float, 16> data;
	};
	struct Page {
		Ref<MultiMesh> mesh;
		PackedFloat32Array data;
		float *rows = nullptr;
		std::vector<Translucent> blend;
		AABB bounds;
		int visible = 0, count = 0, model = 0, next = -1;
		uint64_t region = 0;
	};
	struct Stream {
		std::vector<Page> pages;
		Ref<Resource> original;
		std::vector<Ref<Resource>> models;
		std::vector<real_t> edges;
		std::vector<int> active, savings;
		int stride = 1, used = 0, previous = 0;
		bool casts = false, translucent = false, enclosed = false;
	};
	std::vector<Stream> streams;
	// Numeric view of the directional alternatives. Only equivalence to
	// the full model of the same LOD matters, including shared meshes.
	struct ModelTable {
		std::vector<real_t> edges;
		std::vector<int> models;
		int stride = 1;
		bool casts = false, enclosed = false;
	};
	std::vector<ModelTable> view_models;
	std::vector<std::pair<int, Ref<MultiMesh>>> additions;
	std::vector<Transform3D> warnings;
	struct Visibility {
		int64_t generation = 0;
		bool close = false, shadows = true;
	};
	std::vector<Visibility> visibility;
	std::vector<std::pair<int, int>> draw_order;
	int page_size = 0;
	struct ViewMetrics {
		int parts = 0, hidden = 0;
		int64_t single = 0, closed = 0, mirrored = 0;
	};
	ViewMetrics submitted;

	Dictionary view_metrics() const {
		int allocated = 0, active = 0;
		for (const Stream &s : streams) {
			allocated += int(s.pages.size());
			active += s.used;
		}
		Dictionary result;
		result["allocated_pages"] = allocated;
		result["active_pages"] = active;
		result["parts"] = submitted.parts;
		result["hidden"] = submitted.hidden;
		result["single_saved"] = submitted.single;
		result["closed_saved"] = submitted.closed;
		result["mirrored_saved"] = submitted.mirrored;
		return result;
	}

	// ArrayMesh allocates a vertex buffer per fixed LOD and per direction.
	// Keep every input byte of every referenced vertex, including UV seams.
	// Only the R2 uncompressed, unskinned Godot 4.7 layout is eligible.
	void compact_lod(Dictionary surface) const {
		const int64_t format = surface.get("format", 0);
		const int64_t n = surface.get("vertex_count", 0);
		// Format version 2, position, normal, tangent, UV, 16-bit indices.
		if (format != 0x800001017LL || n < 3 || n >= 65536) return;
		const PackedByteArray src = surface.get("vertex_data", PackedByteArray());
		const PackedByteArray uv = surface.get("attribute_data", PackedByteArray());
		const PackedByteArray idx = surface.get("index_data", PackedByteArray());
		if (src.size() != n * 20 || uv.size() != n * 8 || idx.is_empty() || idx.size() % 6) return;
		std::vector<uint16_t> lookup(n, 65535), order;
		order.reserve(n);
		const uint8_t *input = idx.ptr();
		PackedByteArray indices;
		indices.resize(idx.size());
		uint8_t *out = indices.ptrw();
		const int64_t bytes = idx.size();
		for (int64_t j = 0; j < bytes; j += 2) {
			const uint16_t old = input[j] | (uint16_t(input[j+1]) << 8);
			if (old >= n) return;
			if (lookup[old] == 65535) {
				lookup[old] = uint16_t(order.size());
				order.push_back(old);
			}
			out[j] = uint8_t(lookup[old]);
			out[j+1] = uint8_t(lookup[old] >> 8);
		}
		const int count = int(order.size());
		if (count < 3 || count == n) return;
		PackedByteArray vertices, attributes;
		vertices.resize(count * 20);
		attributes.resize(count * 8);
		uint8_t *v = vertices.ptrw(), *a = attributes.ptrw();
		const uint8_t *source = src.ptr(), *coords = uv.ptr();
		for (int i = 0; i < count; ++i) {
			const int j = order[i];
			std::copy_n(source + j * 12, 12, v + i * 12);
			std::copy_n(source + n * 12 + j * 8, 8, v + count * 12 + i * 8);
			std::copy_n(coords + j * 8, 8, a + i * 8);
		}
		surface["vertex_count"] = count;
		surface["vertex_data"] = vertices;
		surface["attribute_data"] = attributes;
		surface["index_data"] = indices;
	}

	static void bind_view() {
		ClassDB::bind_method(D_METHOD("compact_lod", "surface"), &AsterSwarmMarch::compact_lod);
		ClassDB::bind_method(D_METHOD("view_lights", "cell", "spots"), &AsterSwarmMarch::view_lights);
		ClassDB::bind_method(D_METHOD("view_metrics"), &AsterSwarmMarch::view_metrics);
		ClassDB::bind_method(D_METHOD("view_growth"), &AsterSwarmMarch::view_growth);
		ClassDB::bind_method(D_METHOD("facing_indices", "vertices", "triangles", "two_sided"), &AsterSwarmMarch::facing_indices, DEFVAL(false));
		ClassDB::bind_method(D_METHOD("view_lods", "stream", "meshes", "edges", "savings"), &AsterSwarmMarch::view_lods, DEFVAL(PackedInt32Array()));
		ClassDB::bind_method(D_METHOD("view_setup", "pages", "parts", "casts", "capacity", "alternates"), &AsterSwarmMarch::view_setup, DEFVAL(PackedInt32Array()));
		ClassDB::bind_method(D_METHOD("render_parts", "camera", "frustum", "shadows", "pixel", "render_scale"), &AsterSwarmMarch::render_parts, DEFVAL(0.), DEFVAL(1.));
	}

#include "swarm_facets.h"

	// Partition, never reject, opaque fixed-LOD shadow sources. A single
	// broad MultiMesh box can otherwise be submitted to several unrelated
	// local shadow maps. Godot retains the final say on every light/cascade.
	struct LightRegion {
		Vector3 origin, axis;
		Vector3 sides[4];
		real_t range = 0;
		bool touches(const Vector3 &center, const Vector3 &extents) const {
			const Vector3 delta = center - origin;
			const real_t along = axis.dot(delta), margin = axis.abs().dot(extents);
			if (along < -margin || along > range + margin) return false;
			for (const Vector3 &n : sides)
				if (n.dot(delta) < -n.abs().dot(extents)) return false;
			return true;
		}
	};
	std::vector<LightRegion> spot_groups;
	real_t cell_scale = 0;
	bool view_lights(double cell, const PackedVector3Array &data) {
		if (!std::isfinite(cell) || cell < 0 || data.size() % 4 || data.size() > 64) return false;
		std::vector<LightRegion> groups;
		for (int j = 0; j < data.size(); j += 4) {
			for (int k = 0; k < 4; ++k)
				if (!data[j+k].is_finite()) return false;
			LightRegion lamp;
			lamp.origin = data[j];
			lamp.range = data[j+1].length();
			if (!(lamp.range > 0)) return false;
			lamp.axis = data[j+1] / lamp.range;
			for (int k = 0; k < 4; ++k)
				lamp.sides[k] = lamp.axis + data[j+2+k/2] * (k%2 ? 1.f : -1.f);
			groups.push_back(lamp);
		}
		spot_groups.swap(groups);
		cell_scale = cell >= 1. ? real_t(1./cell) : 0;
		return true;
	}
	uint64_t partition(const Vector3 &center, const Vector3 &extents) const {
		uint64_t zone = 0;
		if (cell_scale > 0) {
			for (int k = 0; k < 3; ++k)
				zone = (zone << 16) | uint16_t(int(std::floor(center[k] * cell_scale)));
		}
		for (const LightRegion &lamp : spot_groups)
			zone = (zone << 1) | uint64_t(lamp.touches(center, extents));
		return zone;
	}

	bool view_lods(int stream, const Array &meshes, const PackedFloat32Array &edges,
			const PackedInt32Array &savings) {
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
		if (!savings.is_empty() && savings.size() != meshes.size()) return false;
		s.savings.assign(meshes.size(), 0);
		if (!savings.is_empty()) std::copy_n(savings.ptr(), savings.size(), s.savings.begin());
		s.models.swap(models);
		s.stride = stride;
		s.edges.assign(edges.ptr(), edges.ptr() + edges.size());
		s.active.resize(s.models.size() + (s.casts ? s.edges.size() + 1 : 0));
		ModelTable &table = view_models[stream];
		table.edges = s.edges;
		table.stride = stride;
		table.models.resize(s.models.size());
		for (int j = 1; j < int(s.models.size()); ++j) {
			const int full = 1 + (j-1)/stride * stride;
			table.models[j] = s.models[j] == s.models[full] ? full : j;
		}
		return true;
	}

	// The initial roster only hints at capacity. Allocate new pages at a
	// stream's high-water mark, never resize visible buffers or lose a frame.
	// Keep the CPU mirror just as in the scene-side initial allocation.
	void grow_stream(int index) {
		Stream &s = streams[index];
		s.pages.emplace_back();
		Page &p = s.pages.back();
		p.mesh.instantiate();
		p.mesh->set_transform_format(MultiMesh::TRANSFORM_3D);
		p.mesh->set_use_colors(true);
		p.mesh->set("mesh", s.original);
		p.mesh->set_instance_count(page_size);
		p.mesh->set_instance_transform(0, Transform3D());
		p.mesh->set_visible_instance_count(0);
		p.data.resize(page_size * 16);
		if (s.translucent) p.blend.resize(page_size);
		additions.emplace_back(index, p.mesh);
	}

	// The view attaches these resources before the current frame is drawn.
	Array view_growth() {
		Array result;
		for (const auto &item : additions) {
			result.push_back(item.first);
			result.push_back(item.second);
		}
		additions.clear();
		return result;
	}

	// Parts in ascending species order. A positive alternate selects a
	// distant non-caster, a negative one the double-sided interior finish.
	bool view_setup(const Array &pages, const PackedInt32Array &parts, const PackedByteArray &casts,
			int capacity, const PackedInt32Array &alternates) {
		streams.clear();
		visibility.clear();
		additions.clear();
		spot_groups.clear();
		cell_scale = 0;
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
		view_models.assign(pages.size(),ModelTable{});
		for (int j = 0; j < pages.size(); ++j) {
			Stream &stream = streams[j];
			stream.casts = casts[j] & 1;
			stream.translucent = casts[j] & 2;
			stream.enclosed = casts[j] & 4;
			view_models[j].casts = stream.casts;
			view_models[j].enclosed = stream.enclosed;
			stream.active.resize(1);
			const Array groups = pages[j];
			if (groups.is_empty()) return false;
			stream.pages.resize(groups.size());
			for (int k = 0; k < groups.size(); ++k) {
				Page &p = stream.pages[k];
				p.mesh = groups[k];
				if (p.mesh.is_null() || p.mesh->get_instance_count() != capacity) return false;
				if (k == 0) stream.original = p.mesh->get("mesh");
				p.data.resize(capacity * 16);
				if (stream.translucent) p.blend.resize(capacity);
			}
		}
		return true;
	}

	// Match Forward+ in Godot 4.7.2. The distance is to the nearest
	// point of this posed AABB, before merging unrelated instances.
	template <class Models>
	static int select_model(const Models &s, const Transform3D &pose, const AABB &bounds,
			const Vector3 &camera, real_t pixel, real_t scale, bool outside, bool interior_safe, int &bucket,
			const std::vector<Vector3> &views, const std::vector<int> *view_octants) {
		bucket = 0;
		if (pixel <= 0 || s.edges.empty()) return 0;
		const Vector3 delta = (bounds.get_center() - camera).abs() - bounds.size * .5f;
		real_t distance = delta.max(Vector3()).length() * pixel;
		// In the distance the imported error bounds are in pixels of the
		// 3D buffer. Keep full output precision near the eye and in optics.
		// Use projected size, so there is no hard world-space switch.
		if (scale < 1.f && distance > .035f)
			distance /= Math::lerp(1.f, scale, Math::smoothstep(.035f, .09f, distance));
		int lod = 0;
		while (lod < int(s.edges.size()) && s.edges[lod] <= distance) ++lod;
		int model = lod ? 1 + (lod - 1) * s.stride : 0;
		// Isolate off-camera casters. Their complete geometry still
		// reaches the engine for light and cascade culling.
		if (outside) {
			bucket = int(s.models.size()) + lod;
			return model;
		}
		// The eye is transformed by the full inverse, including reflections.
		// Only certified non-casting, opaque skins use this for either sign.
		if (lod && s.stride > 1 && (s.enclosed ? interior_safe : pose.basis.determinant() > 0)) {
			const Vector3 eye = pose.affine_inverse().xform(camera);
			if (eye.length_squared() >= 100.f) {
				const Vector3 ray = eye.normalized();
				const int octant = (ray.x < 0) | ((ray.y < 0) << 1) | ((ray.z < 0) << 2);
				for (int k : view_octants[octant]) {
					if (views[k].dot(ray) < .92f) continue;
					if (s.models[model + k + 1] != s.models[model]) model += k + 1;
					break;
				}
			}
		}
		bucket = model;
		return model;
	}

	struct Projection {
		const Vector3 *normals, *axes;
		const real_t *depths;
		int planes;
		Vector3 camera;
		real_t pixel, render_scale;
		bool shadows;
		const std::vector<Vector3> *directions;
		const std::vector<int> *octants;

		template <class Models>
		int classify(const Models &s, const Transform3D &pose, const AABB &bounds,
				bool beyond, int checks, int &bucket) const {
			const Vector3 center = bounds.get_center();
			bool outside = beyond;
			for (int k = 0; k < checks; ++k) {
				if (normals[k].dot(center) <= depths[k] + axes[k].dot(bounds.size)) continue;
				outside = true;
				break;
			}
			if (outside && (!s.casts || !shadows)) return -1;
			// Full geometry in the near field and if the near plane
			// can clip away the enclosing front surface.
			const bool safe = !s.enclosed || (planes == 6 &&
					normals[0].dot(center) + axes[0].dot(bounds.size) < depths[0] - .05f &&
					(center - camera).length_squared() > 100.f);
			return select_model(s, pose, bounds, camera, pixel, render_scale, outside, safe, bucket, *directions, octants);
		}
	};

	struct ViewPart {
		Transform3D pose;
		AABB bounds;
		int stream, part, model, bucket;
	};
	std::vector<ViewPart> staged_parts;
	struct ViewActor {
		Transform3D root;
		PoseFrame frame;
		size_t begin, end;
		int checks;
		bool beyond, falling;
	};
	std::vector<ViewActor> staged_actors;
	struct ViewBatch {
		const Projection &projection;
		const ModelTable *models;
		const ViewActor *actors;
		ViewPart *parts;
		size_t count;
		static constexpr uint32_t WORKERS = 3;
		static constexpr size_t CHUNK = 24;

		// Workers read a numeric snapshot and immutable atlas floats.
		// Each owns whole actors, including all their output slots.
		static void prepare(void *context, uint32_t lane) {
			const auto &batch = *static_cast<const ViewBatch *>(context);
			for (size_t first = lane * CHUNK; first < batch.count; first += CHUNK * (WORKERS + 1)) {
				const size_t end = std::min(first+CHUNK,batch.count);
				for (size_t k = first; k < end; ++k) {
					const auto &a = batch.actors[k];
					for (size_t j = a.begin; j < a.end; ++j) {
						auto &p = batch.parts[j];
						p.pose = a.root * (a.frame.base ? a.frame.sample(p.part) : p.pose);
						p.bounds = p.pose.xform(p.bounds);
						p.model = batch.projection.classify(batch.models[p.stream],p.pose,p.bounds,a.beyond,a.checks,p.bucket);
					}
				}
			}
		}

		void run(WorkerThreadPool *pool) {
			const auto group = pool->add_native_group_task(prepare,this,WORKERS,WORKERS,true);
			prepare(this,WORKERS);
			if (group >= 0) pool->wait_for_group_task_completion(group);
			else for (uint32_t lane = 0; lane < WORKERS; ++lane) prepare(this,lane);
		}
	};

	void submit_part(int stream, const Transform3D &pose, const AABB &bounds, int model,
			int bucket, bool falling, const Vector3 &camera, const Vector3 &ahead, bool shadows) {
		Stream &s = streams[stream];
		const Vector3 center = bounds.get_center();
		const bool mirrored = pose.basis.determinant() < 0;
		++submitted.parts;
		if (model > 0) {
			const int saved = s.savings[model];
			if (s.enclosed) {
				submitted.closed += saved;
				if (mirrored) submitted.mirrored += saved;
			} else submitted.single += saved;
		}
		const bool split = (cell_scale > 0 || !spot_groups.empty()) && shadows &&
				s.casts && !s.translucent && model > 0;
		const uint64_t region = split ? partition(center, bounds.size * .5f) : 0;
		int cursor = s.active[bucket];
		while (cursor >= 0 && s.pages[cursor].region != region)
			cursor = s.pages[cursor].next;
		if (cursor < 0 || s.pages[cursor].count == page_size) {
			if (s.used >= int(s.pages.size())) grow_stream(stream);
			cursor = s.used++;
			Page &p = s.pages[cursor];
			p.region = region;
			p.next = s.active[bucket];
			s.active[bucket] = cursor;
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
		float *row;
		if (s.translucent) {
			p.blend[index].depth = ahead.dot(center - camera);
			row = p.blend[index].data.data();
		} else {
			// Acquire writable storage once per page, before any
			// submission can share its packed buffer with the server.
			if (!index) p.rows = p.data.ptrw();
			row = p.rows + 16 * index;
		}
		for (int r = 0; r < 3; ++r) {
			for (int c = 0; c < 3; ++c) *row++ = pose.basis[r][c];
			*row++ = pose.origin[r];
		}
		// COLOR carries winding and heat without a per-vertex pose fetch.
		*row++ = mirrored ? 1.f : 0.f;
		*row++ = falling ? 0.f : 1.f;
		*row++ = 0.f;
		*row = 1.f;
	}

	bool render_parts(Transform3D camera, const TypedArray<Plane> &frustum, bool shadows, double pixel = 0., double render_scale = 1.) {
		if (streams.empty() || !samples || !std::isfinite(render_scale) || render_scale <= 0.) return false;
		submitted = ViewMetrics{};
		visibility.resize(walkers.size());
		Vector3 normals[6], axes[6];
		real_t depths[6], spans[6];
		const int planes = MIN(6, int(frustum.size()));
		for (int j = 0; j < planes; ++j) {
			const Plane plane = frustum[j];
			normals[j] = plane.normal;
			axes[j] = plane.normal.abs() * .5f;
			depths[j] = plane.d + .025f;
			spans[j] = 2.f * (axes[j].x + axes[j].y + axes[j].z);
		}
		const Vector3 ahead = -camera.basis.get_column(2), right = camera.basis.get_column(0);
		draw_order.clear();
		draw_order.reserve(walkers.size());
		for (int i = 0; i < int(walkers.size()); ++i) {
			const Walker &w = walkers[i];
			if (w.buried || (!ids[i] && w.fall_left <= 0)) continue;
			// Reject an incomplete rig before resetting pages or retaining
			// any pose pointers for the worker batch.
			if (rig_for(i).streams.empty()) return false;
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
		// One shared warning mesh. Its pulse follows the next attached egg
		// and disappears immediately on release, interruption or death.
		const auto &warning = rigs[K_THUNDERWING].warning;
		warnings.clear();
		const Projection projection{normals,axes,depths,planes,camera.origin,real_t(pixel),real_t(render_scale),shadows,&views,view_octants};
		auto *pool = draw_order.size() >= 768 ? WorkerThreadPool::get_singleton() : nullptr;
		auto &actors = staged_actors;
		if (pool) actors.reserve(draw_order.size());
		size_t count = 0;
		for (const auto &entry : draw_order) {
			const int i = entry.second;
			const Walker &w = walkers[i];
			const Transform3D root = root_pose(i);
			const Vector2 animation = clip(i);
			const Rig &rig = rig_for(i);
			if (w.kind == K_THUNDERWING && ids[i] && flights[i].mode == BOMBING) {
				const auto &f = flights[i];
				int egg = f.egg;
				while (egg < rig.eggs.size() && (w.missing & egg_mask(i, egg))) ++egg;
				// fly_bomber sets the full delay on the release tick. HQ-14
				// relights the next warning at the following physics step.
				const bool just_released = f.released > 0 && f.left == air_specs[K_THUNDERWING].egg_delay;
				if (egg < rig.eggs.size() && f.left > 0 && !just_released) {
					warnings.push_back(root * local_pose(i, animation, rig.eggs[egg]));
				}
			}
			Visibility &v = visibility[i];
			if (w.kind != K_RIPPER) {
				if (ids[i] && ids[i] != v.generation) v = Visibility{ids[i]};
				const real_t distance = camera.origin.distance_squared_to(root.origin);
				v.close = distance < (v.close ? 49.f : 36.f);
				const real_t limit = v.shadows ? 16.75f : 15.25f;
				v.shadows = distance <= limit * limit;
			}
			// A rigid root preserves measure_rig's swept radius. The cube
			// enclosing that sphere includes every posed part AABB as well.
			// Keep the full per-part test for procedural motion and blends.
			int checks = planes;
			bool beyond = false;
			const bool simple = rig.meshes.empty() && rig.toes.empty() && !stair_fold(i) && tick - w.blend_tick >= 6 && w.kick <= 0;
			const PoseFrame frame = simple ? pose_frame(rig,animation) : PoseFrame{};
			if (simple) {
				checks = 0;
				for (int k = 0; k < planes; ++k) {
					const real_t d = normals[k].dot(root.origin) - depths[k];
					const real_t extent = spans[k] * rig.reach;
					if (d > extent) {
						beyond = true;
						checks = 0;
						break;
					}
					if (d >= -extent) checks = planes;
				}
			}
			if (pool) {
				actors.push_back({root,frame,count,count,checks,beyond,w.fall_left > 0});
				const size_t needed = count + rig.surfaces.size();
				if (needed > staged_parts.size())
					staged_parts.resize(std::max(needed,staged_parts.size()*3/2));
			}
			for (int j = 0; j < int(rig.surfaces.size()); ++j) {
				if (!part_visible(i, j)) continue;
				const int alt = rig.distant[j];
				const int stream = alt > 0 && !v.shadows ? alt - 1 : (alt < 0 && v.close ? -alt - 1 : rig.streams[j]);
				Stream &s = streams[stream];
				if (beyond && (!s.casts || !shadows)) {
					++submitted.hidden;
					continue;
				}
				if (pool) {
					auto &p = staged_parts[count++];
					p.stream = stream;
					p.part = j;
					p.bounds = rig.surfaces[j].box;
					if (!simple) p.pose = local_pose(i,animation,j);
					continue;
				}
				const Transform3D pose = root * (simple ? frame.sample(j) : local_pose(i, animation, j));
				const AABB bounds = pose.xform(rig.surfaces[j].box);
				int bucket;
				const int model = projection.classify(s,pose,bounds,beyond,checks,bucket);
				if (model < 0) { ++submitted.hidden; continue; }
				submit_part(stream,pose,bounds,model,bucket,w.fall_left > 0,camera.origin,ahead,shadows);
			}
			if (pool) actors.back().end = count;
		}
		if (pool && count) {
			ViewBatch batch{projection,view_models.data(),actors.data(),staged_parts.data(),actors.size()};
			batch.run(pool);
			// Publish only after the join, in the same original draw and part
			// order. Page growth, winding, translucent sort and lights stay here.
			for (const ViewActor &a : actors) {
				for (size_t k = a.begin; k < a.end; ++k) {
					const ViewPart &p = staged_parts[k];
					if (p.model < 0) { ++submitted.hidden; continue; }
					submit_part(p.stream,p.pose,p.bounds,p.model,p.bucket,a.falling,camera.origin,ahead,shadows);
				}
			}
		}
		// Drop the frame's atlas pointers but reuse the storage next draw.
		actors.clear();
		if (warning.is_valid()) {
			const int pulses = int(warnings.size());
			if (pulses > warning->get_instance_count())
				warning->set_instance_count(MAX(pulses, 2 * warning->get_instance_count()));
			for (int k = 0; k < pulses; ++k)
				warning->set_instance_transform(k, warnings[k]);
			if (warning->get_visible_instance_count() != pulses)
				warning->set_visible_instance_count(pulses);
		}
		for (Stream &s : streams) {
			for (int page = 0; page < MAX(s.previous, s.used); ++page) {
				Page &p = s.pages[page];
				const int n = page < s.used ? p.count : 0;
				if (n > 0) {
					// Godot sorts transparent pages, not individual instances.
					// Preserve depth order within each page as well.
					if (s.translucent) {
						std::sort(p.blend.begin(), p.blend.begin() + n,
								[](const Translucent &a, const Translucent &b) { return a.depth > b.depth; });
						float *out = p.data.ptrw();
						for (int j = 0; j < n; ++j)
							out = std::copy(p.blend[j].data.begin(), p.blend[j].data.end(), out);
					}
					p.rows = nullptr;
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
