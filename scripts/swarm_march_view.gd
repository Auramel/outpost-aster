extends Node3D

const RUN := preload("res://scripts/swarm_march.gdshader")
const SAMPLES := 340
const GROUP := 40
var _batches: Array[MultiMesh] = []
var _parts := 0
var _surfaces: Array[ShaderMaterial] = []
var _pool: Object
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
		material.set_shader_parameter("paint", source.albedo_texture)
		material.set_shader_parameter("detail", source.normal_texture)
		material.set_shader_parameter("finish", source.roughness_texture)
		material.set_shader_parameter("occlusion", source.ao_texture)
		material.set_shader_parameter("metal", source.metallic)
		material.set_shader_parameter("gloss", source.metallic_specular)
		material.set_shader_parameter("rough", source.roughness)
		_surfaces.append(material)
	for first in range(0, count, GROUP):
		for i in model._parts.size():
			var visual := model._parts[i].visual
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
		surface.set_shader_parameter("thermal", material != null)

func update_instances(data: PackedFloat32Array) -> void:
	if _pool != null:
		_update_wounds()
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
