	static void bind_contacts() {
		ClassDB::bind_method(D_METHOD("contacts"), &AsterSwarmMarch::live_contacts);
		ClassDB::bind_method(D_METHOD("bounds", "id"), &AsterSwarmMarch::bounds);
		ClassDB::bind_method(D_METHOD("recon", "id"), &AsterSwarmMarch::recon);
		ClassDB::bind_method(D_METHOD("dust", "cursor", "limit"), &AsterSwarmMarch::dust);
	}

	Array live_contacts() const {
		PackedInt64Array handles;
		PackedVector3Array centers;
		PackedFloat32Array strengths;
		for (int i = 0; i < ids.size(); ++i) {
			if (!ids[i]) continue;
			handles.push_back(ids[i]);
			centers.push_back(points[i] + Vector3(0,.64,0));
			strengths.push_back(walkers[i].hp);
		}
		Array result;
		result.push_back(handles);
		result.push_back(centers);
		result.push_back(strengths);
		return result;
	}

	AABB bounds(int64_t id) const {
		const int i = resolve(id);
		if (i < 0) return AABB();
		AABB box(points[i] + Vector3(0,.64,0), Vector3());
		for (int p = 0; p < int(surfaces.size()); ++p) {
			if (part_organs[p] >= 0 && (walkers[i].missing & (1ULL << part_organs[p]))) continue;
			box.merge_with(part_pose(i,p).xform(surfaces[p].box));
		}
		return box;
	}

	Dictionary recon(int64_t id) const {
		Dictionary result;
		const int i = resolve(id);
		if (i < 0 || size_t(i) >= routes.size()) return result;
		const Route &r = routes[i];
		PackedFloat32Array loss;
		loss.resize(7);
		loss.fill(0);
		if (size_t(i) < injuries.size() && injuries[i].generation == id) {
			for (int j = 0; j < 7; ++j) loss[j] = injuries[i].loss[j];
		}
		PackedVector3Array path;
		for (int j = r.current; j < r.count; ++j) path.push_back(r.detour[j]);
		if (path.is_empty() && walkers[i].destination.is_finite()) path.push_back(walkers[i].destination);
		result["loss"] = loss;
		result["path"] = path;
		result["stage"] = int(r.stage);
		result["wall"] = r.wall;
		result["target"] = r.target;
		result["gun"] = r.gun;
		result["searching"] = r.search > 0;
		return result;
	}

	PackedVector3Array dust(int cursor, int limit) const {
		PackedVector3Array result;
		for (int pass = 0; pass < 2; ++pass) {
			int ordinal = 0;
			for (int i = 0; i < ids.size() && result.size() < 2LL * limit; ++i) {
				if (!ids[i]) continue;
				if ((ordinal++ < cursor) != (pass == 1)) continue;
				result.push_back(points[i]);
				result.push_back(walkers[i].velocity);
			}
		}
		return result;
	}
