@tool
extends EditorScenePostImport

# Godot 4.7 imports embedded glTF maps into PortableCompressedTexture2D.
# The editor retains the encoded payload until it serializes the scene.
# Compare the entire header and mip chain during import only. Never infer
# equality from a family, filename or an empty buffer.
static func share_orm(material: StandardMaterial3D) -> void:
	if not material.ao_enabled or material.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
		return
	var finish := material.roughness_texture as PortableCompressedTexture2D
	var occlusion := material.ao_texture as PortableCompressedTexture2D
	if not finish or not occlusion or finish == occlusion:
		return
	if finish.resource_local_to_scene or occlusion.resource_local_to_scene or finish.size_override != occlusion.size_override:
		return
	var encoded: Variant = finish.get(&"_data")
	if encoded is PackedByteArray and not encoded.is_empty() and encoded == occlusion.get(&"_data"):
		material.ao_texture = finish

func _post_import(scene: Node) -> Object:
	var visited := {}
	for part: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		if not part.mesh:
			continue
		for surface in part.mesh.get_surface_count():
			var material := part.mesh.surface_get_material(surface) as StandardMaterial3D
			if not material or visited.has(material):
				continue
			visited[material] = true
			share_orm(material)
	return scene
