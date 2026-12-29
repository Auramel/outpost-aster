extends Node3D

const RUN := preload("res://scripts/swarm_march.gdshader")
const SAMPLES := 340
const GROUP := 40
const PAGE := 48
const SHELL := preload("res://scripts/swarm_shell.gdshader")
const JOINT := preload("res://scripts/swarm_joint.gdshader")
const HOT_SHELL := preload("res://scripts/swarm_hot_shell.gdshader")
const HOT_JOINT := preload("res://scripts/swarm_hot_joint.gdshader")
var _batches: Array[MultiMesh] = []
var _parts := 0
var _surfaces: Array[ShaderMaterial] = []
var _pool: Object
var _daylight: Node
var _wounds: MultiMesh

# Sample the original R2 rig once outside the scene tree. Include socket
# offsets and signed mesh scales, so neither the GLB nor the clip is forked.
func _poses(model: AsterBug, tracks: int) -> Image:
	var rows := model._parts.size() * 3
	var image := Image.create_empty(SAMPLES + 1, rows * tracks, false, Image.FORMAT_RGBAF)
	for track in tracks:
		_record(model, image, track)
	return image

# In thirteen idle cycles the tail and jaw nearly return to their starting
# angles. Blend the two non-periodic joints across the last breath.
func _idle(model: AsterBug, t: float) -> void:
	var phase := t * TAU * 13.
	model._phase = phase
	model._chassis_lift = .008
	model._pose_body(0., 0., sin(phase))
	model._write_joints(false, 0., 0., sin(phase), false)
	if t <= 12. / 13.:
		return
	var tail := model._tail.quaternion
	var left := model._jaws[0].quaternion
	var right := model._jaws[1].quaternion
	var blend := smoothstep(12. / 13., 1., t)
	model._phase -= TAU * 13.
	model._write_joints(false, 0., 0., sin(model._phase), false)
	model._tail.quaternion = tail.slerp(model._tail.quaternion, blend)
	model._jaws[0].quaternion = left.slerp(model._jaws[0].quaternion, blend)
	model._jaws[1].quaternion = right.slerp(model._jaws[1].quaternion, blend)

func _record(model: AsterBug, image: Image, track: int) -> void:
	var offset := track * model._parts.size() * 3
	model._pose_clip = [model._run_clip, model._fall_clip, model._melee_clip, null][track]
	for frame in SAMPLES + 1:
		var t := float(frame) / SAMPLES
		match track:
			0:
				model._pose_time = float(frame % SAMPLES) * model._run_clip.length / SAMPLES
			1:
				model._pose_time = .20 + t * AsterBug.FALL_TIME
			2:
				model._pose_time = .39 - AsterBug.WINDUP_TIME + t * (AsterBug.WINDUP_TIME + AsterBug.STRIKE_TIME)
			3:
				_idle(model, t)
		if model._pose_clip != null:
			model._apply_support()
			model._write_support()
		for i in model._parts.size():
			var node: Node3D = model._parts[i].visual
			var pose := node.transform
			while node.get_parent() != model:
				node = node.get_parent()
				pose = node.transform * pose
			for r in 3:
				image.set_pixel(frame, offset + i * 3 + r, Color(pose.basis.x[r], pose.basis.y[r], pose.basis.z[r], pose.origin[r]))

# Mesh.get_faces() rounds the vertices of thin parts. Read the same raw
# buffers as the HQ-14 direct surface, in local space before mirroring.
func _triangles(mesh: Mesh) -> PackedVector3Array:
	var faces := PackedVector3Array()
	for arrays in AsterBug._buffers(mesh):
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if arrays[Mesh.ARRAY_INDEX] == null:
			faces.append_array(vertices)
		else:
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			var offset := faces.size()
			faces.resize(offset + indices.size())
			for i in indices.size():
				faces[offset + i] = vertices[indices[i]]
	return faces

func _rig(model: AsterBug, image: Image, pool: Object) -> bool:
	var triangles := []
	var names := PackedStringArray()
	var organs := PackedInt32Array()
	var meshes := {}
	for piece in model._parts:
		var mesh := piece.visual.mesh
		if not meshes.has(mesh):
			meshes[mesh] = _triangles(mesh)
		triangles.append(meshes[mesh])
		names.append(piece.visual.name)
		organs.append(piece.organ)
	return pool.rig(image.get_data().to_float32_array(), triangles, names, organs, SAMPLES)

func setup(game: Node, count: int, battle := false, pool: Object = null) -> bool:
	var model := AsterBug.new()
	model.setup(game, AsterBug.Kind.GROUND, Vector2.ZERO)
	var tracks := 4 if pool != null else (2 if battle else 1)
	var image := _poses(model, tracks)
	if pool != null:
		if not _rig(model, image, pool):
			model.free()
			return false
		_pool = pool
		_wound_view(model)
		_daylight = game.daylight
		var ready := _pages(model, count)
		model.free()
		return ready
	var poses := ImageTexture.create_from_image(image)
	for i in model._parts.size():
		var mesh := model._parts[i].visual.mesh
		var source := mesh.surface_get_material(0) as StandardMaterial3D
		var material := ShaderMaterial.new()
		material.shader = RUN
		material.set_shader_parameter("poses", poses)
		material.set_shader_parameter("part", i)
		material.set_shader_parameter("parts", model._parts.size())
		var organ := model._parts[i].organ
		material.set_shader_parameter("mask", 1 << organ if organ >= 0 else 0)
		material.set_shader_parameter("mirrored", model._parts[i].visual.transform.basis.determinant() < 0.)
		_finish(material, source)
		_surfaces.append(material)
	for first in range(0, count, GROUP):
		for i in model._parts.size():
			var visual: MeshInstance3D = model._parts[i].visual
			var batch := MultiMesh.new()
			batch.transform_format = MultiMesh.TRANSFORM_3D
			batch.use_custom_data = true
			batch.mesh = visual.mesh
			batch.instance_count = mini(count - first, GROUP)
			var view := MultiMeshInstance3D.new()
			view.multimesh = batch
			view.extra_cull_margin = 2.5
			view.cast_shadow = visual.cast_shadow
			view.lod_bias = visual.lod_bias
			view.material_override = _surfaces[i]
			add_child(view)
			_batches.append(batch)
	_parts = _surfaces.size()
	model.free()
	return true

func _finish(material: ShaderMaterial, source: StandardMaterial3D) -> void:
	material.set_shader_parameter("paint", source.albedo_texture)
	material.set_shader_parameter("detail", source.normal_texture)
	material.set_shader_parameter("finish", source.roughness_texture)
	material.set_shader_parameter("occlusion", source.ao_texture)
	material.set_shader_parameter("metal", source.metallic)
	material.set_shader_parameter("gloss", source.metallic_specular)
	material.set_shader_parameter("rough", source.roughness)

# Reuse the imported vertex/attribute buffers verbatim. Each variant
# selects an existing 16-bit index buffer, with no second LOD selection.
func _indexed(surface: Dictionary, indices: PackedByteArray) -> ArrayMesh:
	var copy := ArrayMesh.new()
	var desc := surface.duplicate()
	desc.erase("lods")
	desc.index_data = indices
	desc.index_count = indices.size() / 2
	copy.set("_surfaces", [desc])
	return copy

func _levels(mesh: ArrayMesh, bias: float, casts: bool, directional: bool) -> Array:
	var surface: Dictionary = mesh.get("_surfaces")[0]
	var levels: Array = surface.get("lods", [])
	if levels.is_empty() or surface.vertex_count >= 65536:
		return []
	var shadow := {}
	if casts:
		if not mesh.shadow_mesh:
			return []
		shadow = mesh.shadow_mesh.get("_surfaces")[0]
		if shadow.get("lods", []).size() != levels.size() or shadow.vertex_count >= 65536:
			return []
	var vertices: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var models := [mesh]
	var edges := PackedFloat32Array()
	for j in range(0, levels.size(), 2):
		var indices: PackedByteArray = levels[j + 1]
		var copy := _indexed(surface, indices)
		if casts:
			# Shared shadow passes use the full imported silhouette, never
			# the subset facing the player.
			copy.shadow_mesh = _indexed(shadow, shadow.lods[j + 1])
		models.append(copy)
		edges.append(levels[j] * bias)
		if directional:
			for subset in _pool.facing_indices(vertices, indices):
				if subset.is_empty() or subset.size() == indices.size():
					models.append(copy)
				else:
					var reduced := _indexed(surface, subset)
					reduced.shadow_mesh = copy.shadow_mesh
					models.append(reduced)
	return [models, edges]

func _pages(model: AsterBug, count: int) -> bool:
	var streams := {}
	var finishes := {}
	var pieces := PackedInt32Array()
	var casts := PackedByteArray()
	var pages := []
	for piece in model._parts:
		var visual: MeshInstance3D = piece.visual
		var mesh := visual.mesh
		var source := mesh.surface_get_material(0) as StandardMaterial3D
		var one_side := source.cull_mode == BaseMaterial3D.CULL_BACK and visual.transform.basis.determinant() > 0.
		var finish := [source, one_side]
		if not finishes.has(finish):
			var mat := ShaderMaterial.new()
			mat.shader = SHELL if one_side else JOINT
			_finish(mat, source)
			finishes[finish] = mat
			_surfaces.append(mat)
		var key := [mesh, finishes[finish], visual.cast_shadow, visual.lod_bias]
		if not streams.has(key):
			streams[key] = pages.size()
			pages.append([])
			casts.append(int(visual.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF))
		pieces.append(streams[key])
	# Both sides of a mirrored pair share the mesh and the stream. The
	# winding of each pose is encoded alongside the instance transform.
	var variants := []
	for key in streams:
		var stream: int = streams[key]
		var levels := _levels(key[0], key[3], casts[stream] != 0, key[1].shader == SHELL)
		variants.append(levels)
		# Each nonempty bucket may end with one partial page.
		var spare := 0
		if not levels.is_empty():
			spare = levels[0].size() - 1
			if casts[stream]:
				spare += levels[1].size() + 1
		for first in range(0, count * pieces.count(stream) + PAGE * spare, PAGE):
			var batch := MultiMesh.new()
			batch.transform_format = MultiMesh.TRANSFORM_3D
			batch.use_colors = true
			batch.mesh = key[0]
			batch.instance_count = PAGE
			# Keep the CPU mirror from the start. In Godot 4.7 a change
			# of mesh otherwise reads the instance buffer back from Metal.
			batch.set_instance_transform(0, Transform3D.IDENTITY)
			batch.visible_instance_count = 0
			var view := MultiMeshInstance3D.new()
			view.multimesh = batch
			view.material_override = key[1]
			view.cast_shadow = key[2]
			view.lod_bias = key[3]
			add_child(view)
			pages[stream].append(batch)
			_batches.append(batch)
	_parts = pieces.size()
	if not _pool.view_setup(pages, pieces, casts, PAGE):
		return false
	for i in variants.size():
		var lods: Array = variants[i]
		if not lods.is_empty() and not _pool.view_lods(i, lods[0], lods[1]):
			return false
	return true

func render_parts(camera: Camera3D) -> void:
	var planes: Array[Plane] = []
	var transform := Transform3D.IDENTITY
	if camera:
		transform = camera.get_camera_transform()
		planes = camera.get_frustum()
	var casts: bool = _daylight._quality != AsterGraphics.Quality.LOW
	var pixel := 0.
	if camera and camera.projection == Camera3D.PROJECTION_PERSPECTIVE:
		var viewport := camera.get_viewport()
		var width := viewport.get_visible_rect().size.x
		if width > 0. and viewport.debug_draw != Viewport.DEBUG_DRAW_DISABLE_LOD:
			pixel = 2. * viewport.mesh_lod_threshold / (camera.get_camera_projection().x.x * width)
	if not _pool.render_parts(transform, planes, casts, pixel):
		push_error("Invalid swarm render batch")
	_update_wounds()

func _wound_view(model: AsterBug) -> void:
	var patch := AsterBugFX.wound(model)
	_wounds = MultiMesh.new()
	_wounds.transform_format = MultiMesh.TRANSFORM_3D
	_wounds.mesh = patch.mesh
	_wounds.instance_count = 1
	_wounds.visible_instance_count = 0
	var view := MultiMeshInstance3D.new()
	view.multimesh = _wounds
	view.cast_shadow = patch.cast_shadow
	add_child(view)

func _update_wounds() -> void:
	var data: PackedFloat32Array = _pool.wounds()
	var count := data.size() / 12
	if count > _wounds.instance_count:
		_wounds.instance_count = maxi(count, _wounds.instance_count * 2)
	if count != _wounds.visible_instance_count:
		_wounds.visible_instance_count = count
	if count > 0:
		data.resize(_wounds.instance_count * 12)
		_wounds.buffer = data

func thermal(material: ShaderMaterial) -> void:
	for surface in _surfaces:
		if _pool == null:
			surface.set_shader_parameter("thermal", material != null)
		elif surface.shader == SHELL or surface.shader == HOT_SHELL:
			surface.shader = HOT_SHELL if material else SHELL
		else:
			surface.shader = HOT_JOINT if material else JOINT

func update_instances(data: PackedFloat32Array) -> void:
	if _pool != null:
		render_parts(null)
		return
	for first in range(0, _batches.size(), _parts):
		var offset := first / _parts * GROUP * 16
		var capacity := _batches[first].instance_count
		var count := clampi((data.size() - offset) / 16, 0, capacity)
		if _batches[first].visible_instance_count != count:
			for i in _parts:
				_batches[first + i].visible_instance_count = count
		if count == 0:
			continue
		var slice := data.slice(offset, offset + count * 16)
		if count < capacity:
			slice.resize(capacity * 16)
		for i in _parts:
			_batches[first + i].buffer = slice
