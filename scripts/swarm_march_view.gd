extends Node3D

const RUN := preload("res://scripts/swarm_march.gdshader")
const SAMPLES := 340
const GROUP := 40
var _batches: Array[MultiMesh] = []
var _parts := 0

# Sample the original R2 rig once outside the scene tree. Include socket
# offsets and signed mesh scales, so neither the GLB nor the clip is forked.
func _poses(model: AsterBug) -> ImageTexture:
	var image := Image.create_empty(SAMPLES + 1, model._parts.size() * 3, false, Image.FORMAT_RGBAF)
	model._pose_clip = model._run_clip
	for frame in SAMPLES + 1:
		model._pose_time = float(frame % SAMPLES) * model._run_clip.length / SAMPLES
		model._apply_support()
		model._write_support()
		for i in model._parts.size():
			var node: Node3D = model._parts[i].visual
			var pose := node.transform
			while node.get_parent() != model:
				node = node.get_parent()
				pose = node.transform * pose
			for r in 3:
				image.set_pixel(frame, i * 3 + r, Color(pose.basis.x[r], pose.basis.y[r], pose.basis.z[r], pose.origin[r]))
	return ImageTexture.create_from_image(image)

func setup(game: Node, count: int) -> void:
	var model := AsterBug.new()
	model.setup(game, AsterBug.Kind.GROUND, Vector2.ZERO)
	var poses := _poses(model)
	var surfaces: Array[ShaderMaterial] = []
	for i in model._parts.size():
		var mesh := model._parts[i].visual.mesh
		var source := mesh.surface_get_material(0) as StandardMaterial3D
		var material := ShaderMaterial.new()
		material.shader = RUN
		material.set_shader_parameter("poses", poses)
		material.set_shader_parameter("part", i)
		material.set_shader_parameter("mirrored", model._parts[i].visual.transform.basis.determinant() < 0.)
		material.set_shader_parameter("paint", source.albedo_texture)
		material.set_shader_parameter("detail", source.normal_texture)
		material.set_shader_parameter("finish", source.roughness_texture)
		material.set_shader_parameter("occlusion", source.ao_texture)
		material.set_shader_parameter("metal", source.metallic)
		material.set_shader_parameter("gloss", source.metallic_specular)
		material.set_shader_parameter("rough", source.roughness)
		surfaces.append(material)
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
			view.material_override = surfaces[i]
			add_child(view)
			_batches.append(batch)
	_parts = surfaces.size()
	model.free()

func update_instances(data: PackedFloat32Array) -> void:
	for first in range(0, _batches.size(), _parts):
		var offset := first / _parts * GROUP * 16
		var slice := data.slice(offset, offset + _batches[first].instance_count * 16)
		for i in _parts:
			_batches[first + i].buffer = slice
