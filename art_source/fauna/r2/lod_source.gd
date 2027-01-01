extends SceneTree

# Input for the offline triangle-distance check. Export the imported streams
# used in the fight, including the particular 16-bit ordering of each LOD.
func _initialize() -> void:
	var dir := "res://.tools/tmp/stage8/lod"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var out := FileAccess.open(dir + "/geometry.txt", FileAccess.WRITE)
	var hashes := {}
	for kind in range(AsterBug.Kind.SUPER_TANK + 1):
		var seen := {}
		for mesh: ArrayMesh in AsterFaunaModels.parts(kind).values():
			if seen.has(mesh):
				continue
			seen[mesh] = true
			var s: Dictionary = mesh.get("_surfaces")[0]
			var levels: Array = s.get("lods", [])
			if levels.is_empty() or s.format != 0x800001017 or s.vertex_count >= 65536:
				continue
			hashes[mesh.resource_name] = hash([s.vertex_data, s.index_data, levels])
			out.store_line("%s %d %d" % [mesh.resource_name, s.vertex_count, 1 + levels.size()/2])
			for p: Vector3 in mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
				out.store_line("%.14f %.14f %.14f" % [p.x,p.y,p.z])
			_write(out, 0., s.index_data)
			for i in range(0, levels.size(), 2):
				_write(out, levels[i], levels[i+1])
	out.close()
	var stamp := FileAccess.open(dir + "/streams.json", FileAccess.WRITE)
	stamp.store_line(JSON.stringify(hashes))
	stamp.close()
	print("LOD SOURCES ", hashes.size())
	quit()

func _write(out: FileAccess, threshold: float, indices: PackedByteArray) -> void:
	var row := PackedStringArray()
	row.append("%.14f" % threshold)
	row.append(str(indices.size()/6))
	for i in range(0, indices.size(), 2):
		row.append(str(indices.decode_u16(i)))
	out.store_line(" ".join(row))
