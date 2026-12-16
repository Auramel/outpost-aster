extends RefCounted

# Loaded externally by render_probe after timing, from the same paused encounter.
# No viewport overrides. The Python pass projects the original wing surfaces
# and local light volumes separately from their *visible* effects on final RGB.
var _view: Transform3D
var _planes: Array[Plane]
var _folder: String
var _shapes := {}
var _wings := []
var _alpha := {}

func capture(game: Node, groups: Dictionary, directory: String, zoom: int) -> void:
	var camera: Camera3D = game.player.eye
	var viewport := camera.get_viewport()
	var hud: AsterHUD = game.hud
	var mask: Control = hud._binocular_mask
	var mode := hud.process_mode
	var gpu := game.find_children("*","GPUParticles3D",true,false)
	var speeds := []
	for emitter: GPUParticles3D in gpu:
		speeds.append(emitter.speed_scale)
		emitter.speed_scale = 0.0
	# HUD uses PROCESS_MODE_ALWAYS and normally restores the mask every frame.
	hud.process_mode = Node.PROCESS_MODE_DISABLED
	_view = camera.get_camera_transform().affine_inverse()
	_planes = camera.get_frustum()
	_folder = directory.path_join("coverage-%d" % zoom)
	DirAccess.make_dir_recursive_absolute(_folder)
	_shapes.clear()
	_wings.clear()
	_alpha.clear()

	await _save(viewport, "base")
	var projection := camera.get_camera_projection()
	var data := {
		"zoom":zoom, "fov":camera.fov, "near":camera.near, "far":camera.far,
		"position":_xyz(camera.global_position), "direction":_xyz(-camera.global_basis.z),
		"scale":[projection.x.x,projection.y.y], "mask":mask.is_visible_in_tree(),
		"draws":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		"primitives":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		"objects":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
		"bugs":_formation(game.assault.enemies), "wings":_wings, "shapes":_shapes, "alpha":_alpha,
		"dust":_billboards(game.dust._sprites), "fumes":_billboards(groups.fumes),
		"drops":game.bug_fx._blood_mesh.visible_instance_count, "chips":game.bug_fx._chip_mesh.visible_instance_count,
	}
	var residue := []
	var plates := []
	for child in game.effects.get_children():
		if child is MeshInstance3D and child.material_override == game.effects._residue:
			residue.append(child)
	for blast in game.effects._blasts:
		plates.append_array([blast.plate,blast.plume])
	data["residue"] = _surfaces(residue)
	data["plates"] = _surfaces(plates)
	var lights := []
	data["lights"] = []
	for lamp: Light3D in game.find_children("*","Light3D",true,false):
		if not lamp.is_visible_in_tree() or lamp.light_energy <= 0.0 or lamp is DirectionalLight3D:
			continue
		var owner := lamp.get_parent()
		if owner is AsterCanyonPracticals:
			var index: int = owner._lights.find(lamp)
			if index >= 0 and index < owner._submitted.size() and owner._submitted[index] == 0:
				continue
		lights.append(lamp)
		var spot := lamp is SpotLight3D
		data.lights.append({
			"position":_xyz(_view * lamp.global_position),
			"axis":_xyz(_view.basis * -lamp.global_basis.z.normalized()),
			"angle":lamp.spot_angle if spot else 180.0,
			"range":lamp.spot_range if spot else lamp.omni_range,
			"shadow":lamp.shadow_enabled,
		})
	var mask_visible := mask.visible
	mask.hide()
	await _save(viewport, "unmasked")
	mask.visible = mask_visible
	var hud_visible := hud.visible
	hud.hide()
	await _save(viewport, "world")
	# Hide one group at a time. Include a second unchanged view after restoration.
	var layers := {
		"wings":groups.wings, "dust":groups.dust, "fumes":groups.fumes,
		"particles":groups.particles + gpu, "embers":gpu, "beams":groups.beams,
		"residue":residue, "plates":plates, "flashes":groups.flashes,
		"lights":lights, "effects":groups.effects, "tracers":groups.tracers,
	}
	for label in layers:
		var changed := []
		for item in layers[label]:
			if item != null and item.visible:
				changed.append(item)
				item.hide()
		await _save(viewport, label)
		for item in changed:
			item.show()
	await _save(viewport, "repeat")
	hud.visible = hud_visible
	hud.process_mode = mode
	for index in gpu.size():
		gpu[index].speed_scale = speeds[index]
	var file := FileAccess.open(_folder.path_join("frame.json"),FileAccess.WRITE)
	file.store_line(JSON.stringify(data))
	file.close()
	print("ASTER COVERAGE ", zoom, "x ", data.fov, " degrees, wings ", _wings.size(), " local lights ", lights.size())

func _save(viewport: Viewport, label: String) -> void:
	for frame in 3:
		await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	if image.save_png(_folder.path_join(label + ".png")) != OK:
		push_error("Failed to save " + label)

func _xyz(point: Vector3) -> Array:
	return [point.x,point.y,point.z]

func _in_view(box: AABB) -> bool:
	for plane in _planes:
		if plane.distance_to(box.get_center()) > plane.normal.abs().dot(box.size * .5):
			return false
	return true

func _formation(enemies: Array) -> Dictionary:
	var counts := {}
	for name in AsterFaunaModels.FAMILIES:
		counts[name] = [0,0,0]
	for bug: AsterBug in enemies:
		var kind: String = AsterFaunaModels.FAMILIES[bug.kind]
		var count := 0
		for part: MeshInstance3D in bug.find_children("*","MeshInstance3D",true,false):
			if part.mesh == null or not part.is_visible_in_tree():
				continue
			var wing := "wing" in part.name.to_lower()
			if wing and _alpha.is_empty():
				_texture(part.get_active_material(0))
			if not _in_view(part.global_transform * part.get_aabb()):
				continue
			count += 1
			if wing:
				_wings.append(_surface(part))
		counts[kind][0] += 1
		counts[kind][1] += int(count > 0)
		counts[kind][2] += count
	return counts

func _texture(material: StandardMaterial3D) -> void:
	var image := material.albedo_texture.get_image()
	if image == null or (image.is_compressed() and image.decompress() != OK):
		push_error("Cannot read the imported membrane texture")
		return
	_alpha.color = material.albedo_color.a
	_alpha.cull = material.cull_mode
	if image.save_png(_folder.path_join("membrane.png")) != OK:
		push_error("Cannot save the imported membrane texture")

func _surfaces(parts: Array) -> Array:
	var surfaces := []
	for part: MeshInstance3D in parts:
		if part.is_visible_in_tree() and _in_view(part.global_transform * part.get_aabb()):
			surfaces.append(_surface(part))
	return surfaces

func _surface(part: MeshInstance3D) -> Dictionary:
	var key := str(part.mesh.get_instance_id())
	if not _shapes.has(key):
		var arrays := part.mesh.surface_get_arrays(0)
		var vertices := []
		for point: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
			vertices.append(_xyz(point))
		var indices := []
		if arrays[Mesh.ARRAY_INDEX] != null:
			indices = Array(arrays[Mesh.ARRAY_INDEX])
		_shapes[key] = {"vertices":vertices, "indices":indices if not indices.is_empty() else range(vertices.size())}
	var pose := _view * part.global_transform
	return {
		"mesh":key, "origin":_xyz(pose.origin),
		"basis":[_xyz(pose.basis.x),_xyz(pose.basis.y),_xyz(pose.basis.z)],
	}

func _billboards(sprites: Array) -> Array:
	var result := []
	for sprite: Sprite3D in sprites:
		if sprite.is_visible_in_tree():
			var scale := sprite.global_basis.get_scale().abs() * sprite.pixel_size
			result.append([_xyz(_view * sprite.global_position),
				sprite.texture.get_width() * scale.x, sprite.texture.get_height() * scale.y])
	return result
