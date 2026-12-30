@tool
extends EditorScenePostImport

# Measure the real plate edges once, after Godot has generated LODs. A point on
# a convex quad has four linear distances to its sides, with no diagonal seam.
# CUSTOM0.x is the lowest side. Unpaired faces keep all four distances zero.
func _post_import(scene: Node) -> Object:
	var visited := {}
	for part: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		var mesh := part.mesh as ArrayMesh
		if mesh == null or visited.has(mesh):
			continue
		visited[mesh] = true
		var surfaces: Array = mesh.get("_surfaces")
		var changed := false
		for i in surfaces.size():
			var material := mesh.surface_get_material(i)
			if not material or not material.resource_name.begins_with("Oxide | "):
				continue
			var data: Dictionary = surfaces[i]
			# The four fortress packs use only RGBA8 attributes, without UVs.
			# The clinic's original cut shell has no vertex colours. Zero red
			# means bare metal in the shader, with no inherited deposits.
			var colors: PackedByteArray = data.get("attribute_data", PackedByteArray())
			if (data.format & Mesh.ARRAY_FORMAT_COLOR) == 0 and colors.is_empty():
				colors.resize(data.vertex_count * 4)
				for v in data.vertex_count:
					colors[v * 4 + 3] = 255
				data.format |= Mesh.ARRAY_FORMAT_COLOR
			if colors.size() != data.vertex_count * 4:
				push_error("Unexpected fortress attributes on " + part.name)
				continue
			var arrays := mesh.surface_get_arrays(i)
			var edges := _distances(arrays[Mesh.ARRAY_VERTEX], arrays[Mesh.ARRAY_INDEX], colors)
			data.attribute_data = edges
			data.format |= Mesh.ARRAY_FORMAT_CUSTOM0 | (Mesh.ARRAY_CUSTOM_RGBA_HALF << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
			changed = true
		if changed:
			# Keep the original vertex, normal, index and LOD buffers byte-for-byte.
			var shadow := mesh.shadow_mesh
			mesh.clear_surfaces()
			mesh.set("_surfaces", surfaces)
			mesh.shadow_mesh = shadow
	return scene

func _distances(points: PackedVector3Array, indices: PackedInt32Array, colors: PackedByteArray) -> PackedByteArray:
	var output := PackedByteArray()
	output.resize(points.size() * 12)
	var uses := PackedInt32Array()
	uses.resize(points.size())
	var neighbours := PackedInt32Array()
	neighbours.resize(points.size())
	for i in points.size():
		output.encode_u32(i * 12, colors.decode_u32(i * 4))
	for i in range(0, indices.size(), 3):
		for j in 3:
			var v := indices[i + j]
			uses[v] += 1
			neighbours[v] += i
	for i in range(0, indices.size(), 3):
		for j in 3:
			var a := indices[i + j]
			if uses[a] != 1:
				continue
			var b := indices[i + (j + 1) % 3]
			var d := indices[i + (j + 2) % 3]
			var other := neighbours[b] - i
			if uses[b] != 2 or uses[d] != 2 or other <= i or neighbours[d] - i != other:
				continue
			var c := indices[other] + indices[other + 1] + indices[other + 2] - b - d
			if uses[c] != 1:
				continue
			var diagonal := points[d] - points[b]
			var front := diagonal.cross(points[a] - points[b]).normalized()
			if front.dot(diagonal.cross(points[b] - points[c]).normalized()) > .999:
				_plate(points, [a,b,c,d], output)
			break
	return output

func _plate(points: PackedVector3Array, quad: Array, output: PackedByteArray) -> void:
	var bottom := 0
	var low := INF
	for i in 4:
		var y := points[quad[i]].y + points[quad[(i+1)%4]].y
		if y < low:
			low = y
			bottom = i
	for i in 4:
		var first := points[quad[i]]
		var side := (points[quad[(i+1)%4]] - first).normalized()
		var channel := (i - bottom + 4) % 4
		for j in [2,3]:
			var v: int = quad[(i+j)%4]
			var distance := side.cross(points[v] - first).length()
			output.encode_half(v * 12 + 4 + channel * 2, distance)
