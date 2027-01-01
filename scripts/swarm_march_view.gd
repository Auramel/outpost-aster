extends Node3D

const RUN := preload("res://scripts/swarm_march.gdshader")
const THUNDER := preload("res://scripts/thunderwing.gd")
const MEMBRANE := preload("res://scripts/swarm_wings.gdshader")
const WINGS := preload("res://scripts/swarm_wings.gd")
const SAMPLES := 340
const Kind = AsterBug.Kind
const FAN := preload("res://scripts/swarm_fan.gdshader")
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
var _passengers := false
var _stream_keys := []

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
func _idle(model: AsterBug, t: float, track := 3) -> void:
	var phase := t * TAU * 13.
	if track > 3:
		WINGS.passenger(model, phase, track == 4)
	else:
		model._phase = phase
		model._chassis_lift = .008 if model.kind == Kind.GROUND else .009
		model._pose_body(0., 0., sin(phase))
		model._write_joints(false, 0., 0., sin(phase), false)
	if t <= 12. / 13.:
		return
	var tail := model._tail.quaternion
	var left := model._jaws[0].quaternion
	var right := model._jaws[1].quaternion
	var blend := smoothstep(12. / 13., 1., t)
	model._phase -= TAU * 13.
	model._write_joints(track == 5, 0., 0., sin(model._phase), track == 4)
	model._tail.quaternion = tail.slerp(model._tail.quaternion, blend)
	model._jaws[0].quaternion = left.slerp(model._jaws[0].quaternion, blend)
	model._jaws[1].quaternion = right.slerp(model._jaws[1].quaternion, blend)

# Static channels from the detached reference. Use the same procedural
# joints as HQ-14 for actions that supersede the planted support tracks.
func _action(model: AsterSpecialBug, track: int, t: float) -> void:
	var heavy := model.is_tank()
	var walking := (model.kind == Kind.TANK and track == 4) or (model.kind == Kind.RAM and track == 6)
	var melee := heavy and track == 6
	var elapsed := t * (AsterBug.WINDUP_TIME + AsterBug.STRIKE_TIME)
	var winding := melee and elapsed < AsterBug.WINDUP_TIME
	model._attack_target = model._look if winding else null
	model._windup_left = AsterBug.WINDUP_TIME - elapsed if winding else 0.
	model._strike_left = AsterBug.WINDUP_TIME + AsterBug.STRIKE_TIME - elapsed if melee and not winding else 0.
	if track == 7 or track == 10:
		model._strike_left = (1. - t) * AsterBug.STRIKE_TIME
	var windup := smoothstep(0., AsterBug.WINDUP_TIME, elapsed) if winding else 0.
	var strike := smoothstep(0., AsterBug.STRIKE_TIME, model._strike_left)
	var duration := 1.
	model.state = &"front"
	match model.kind:
		Kind.SHOOTER:
			model.state = &"shooter_aim"
			duration = AsterSpecialBug.SHOOT_WINDUP
		Kind.RAM:
			model.state = [&"dig", &"ram_windup", &"ram_charge"][track - 4]
			duration = model._balance.ram_dig_time if track == 4 else AsterSpecialBug.RAM_WINDUP
		Kind.CATAPULT:
			model.state = &"catapult_dig" if track == 4 else &"catapult_throw"
			duration = AsterSpecialBug.DIG_TIME if track == 4 else AsterSpecialBug.THROW_TIME
		Kind.SUPER_TANK:
			# Normal lift/recovery and their enraged counterparts. A throw
			# does not cancel the lowered head or the opened jaws.
			model.enraged = track in [5, 6, 8, 9, 10]
			duration = AsterSpecialBug.Roles.THROW_WINDUP
			model._throw_left = maxf(.000001, duration * (1. - t)) if track == 4 or track == 9 else 0.
			walking = track == 8
	model._action_left = (1. - t) * duration
	model.velocity = Vector3.FORWARD if walking else Vector3.ZERO
	model._phase = t * TAU if walking else (t * TAU * 13. if heavy and track == 5 else t * duration * 4.2)
	# Keep the six planted limbs during a charge, guarding or rage.
	# Pose the prow and jaw hinges on top of the same travel/contact clip.
	if walking or melee:
		model._pose_clip = model._run_clip if walking else model._melee_clip
		model._pose_time = t * model._run_clip.length if walking else .39 - AsterBug.WINDUP_TIME + elapsed
		model._apply_support()
		model._write_support()
		model._pose_clip = null
		match model.kind:
			Kind.RAM:
				model._prow.rotation.x -= .136
			Kind.SUPER_TANK:
				model._pose_jaws(1., strike)
		return
	model._chassis_lift = .009
	model._pose_body(windup, strike, sin(model._phase))
	model._write_joints(walking, windup, strike, sin(model._phase), false)
	model._role_pose(duration / SAMPLES, model.kind == Kind.TANK)

# The GLB rigs use signed scales on their pivots. Resolve the imported
# animation channels directly, without running a scene-tree AnimationPlayer.
func _full_rig(model: AsterBug, image: Image) -> float:
	var player: AnimationPlayer = model.rig._player
	var animation := player.get_animation(AsterFaunaModels.FAMILIES[model.kind])
	var joints: Array[Node3D] = []
	for track in animation.get_track_count():
		var path := animation.track_get_path(track)
		joints.append(model.rig._pivots[String(path.get_name(path.get_name_count() - 1))])
	for frame in SAMPLES + 1:
		var t := animation.length * frame / SAMPLES
		for track in joints.size():
			match animation.track_get_type(track):
				Animation.TYPE_POSITION_3D:
					joints[track].position = animation.position_track_interpolate(track, t)
				Animation.TYPE_ROTATION_3D:
					joints[track].quaternion = animation.rotation_track_interpolate(track, t)
				Animation.TYPE_SCALE_3D:
					joints[track].scale = animation.scale_track_interpolate(track, t)
		_store_frame(model, image, frame, 0)
	return animation.length

func _store_frame(model: AsterBug, image: Image, frame: int, offset: int, lean := Transform3D.IDENTITY) -> void:
	for i in model._parts.size():
		var node: Node3D = model._parts[i].visual
		var pose := node.transform
		while node.get_parent() != model:
			var parent := node.get_parent_node_3d()
			if lean != Transform3D.IDENTITY and parent == model._look and node not in model._legs:
				pose = lean * pose
			node = parent
			pose = node.transform * pose
		for r in 3:
			image.set_pixel(frame, offset + i * 3 + r, Color(pose.basis.x[r], pose.basis.y[r], pose.basis.z[r], pose.origin[r]))

func _record(model: AsterBug, image: Image, track: int) -> void:
	var offset := track * model._parts.size() * 3
	# On the planted tracks retain the guarding and rage pitch from _role_pose.
	# Rotate the carapace and jaws around the middle shoulder line, leaving
	# all six support chains (including both mallets) in the authored clip.
	var lean := Transform3D.IDENTITY
	var guard := model.kind == Kind.TANK and track in [4, 6]
	var rage := model.kind == Kind.SUPER_TANK and track in [8, 6]
	if guard or rage:
		var pivot := model._legs[1].position.lerp(model._legs[4].position, .5)
		var turn := Basis(Vector3.RIGHT, -.10 if guard else -.13)
		lean = Transform3D(turn, pivot - turn * pivot)
	model._pose_clip = [model._run_clip, model._fall_clip, model._melee_clip][track] if track < 3 else null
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
				if model is AsterSpecialBug:
					model._role_pose(1., false)
			_:
				if model.kind == Kind.GROUND:
					_idle(model, t, track)
				else:
					_action(model as AsterSpecialBug, track, t)
		if model._pose_clip != null:
			model._apply_support()
			model._write_support()
		_store_frame(model, image, frame, offset, lean)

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

func setup_species(game: Node, count: int, pool: Object, models: Array, capacities: PackedInt32Array) -> bool:
	if count < 0 or models.size() != capacities.size():
		return false
	_pool = pool
	_daylight = game.daylight
	_passengers = models.size() > Kind.TRANSPORTER and models[Kind.TRANSPORTER] != null
	for kind in models.size():
		var model := models[kind] as AsterBug
		if not model:
			if capacities[kind] > 0:
				return false
			continue
		if _wounds == null:
			_wound_view(model)
		if model.kind != kind or capacities[kind] < 0 or not _species_rig(model, clampi(capacities[kind], 1, PAGE)):
			return false
	# Simulation quotas are independent of drawable high-water marks.
	# In a match all thirteen templates may be present before the first spawn.
	return _all_pages(models, pool.composition())

func _species_rig(model: AsterBug, capacity: int) -> bool:
	# The crusher carries the catapult projectile without inheriting the
	# creature's enlarged scale. It is not a damage surface in HQ-14.
	if model.kind == Kind.SUPER_TANK:
		var crusher := model as AsterSpecialBug
		crusher._rock = AsterFaunaModels.attach(Kind.CATAPULT, crusher._look, &"Rock", &"crusher_rock",
			Vector3.ZERO, Vector3.ONE * (AsterBugProjectile.ROCK_SCALE / crusher._tank_scale))
		var carried := AsterBug.DirectPart.new()
		carried.visual = crusher._rock
		var mesh := crusher._rock.mesh
		if not AsterBug._surfaces.has(mesh):
			AsterBug._surfaces[mesh] = AsterBug._direct_surface(mesh)
		carried.surface = AsterBug._surfaces[mesh]
		carried.box = mesh.get_aabb()
		model._parts.append(carried)
	var trees := []
	var boxes := []
	var names := PackedStringArray()
	var organs := PackedInt32Array()
	# Anchor, carried projectile and their parent parts (-1 if unrelated).
	var sockets := PackedInt32Array([-1, -1, -1, -1])
	var wings := {}
	if model.kind == Kind.THUNDERWING:
		var eggs := PackedInt32Array()
		eggs.resize(THUNDER.EGGS)
		eggs.fill(-1)
		wings = {"eggs": eggs, "warning": WINGS.warning(self, (model as THUNDER)._signal, capacity)}
	for i in model._parts.size():
		var piece := model._parts[i]
		var key := piece.visual.get_parent().name if model.rig else piece.visual.name
		if model.kind == Kind.THUNDERWING and String(key).begins_with("Egg"):
			wings.eggs[String(key).substr(3).to_int()] = i
		match key:
			&"Core", &"shooter_quills", &"catapult_scoop", &"flight_needle":
				sockets[0] = i
			&"Howitzer":
				sockets[2] = i
			&"bug_rock", &"crusher_rock":
				sockets[1] = i
				if model.kind == Kind.SUPER_TANK:
					sockets[0] = i
		trees.append(piece.surface)
		boxes.append(piece.box)
		names.append(piece.visual.name)
		organs.append(piece.organ)
	if model.kind == Kind.CATAPULT:
		sockets[3] = sockets[0]
	var image: Image
	var period: float
	if model.rig:
		image = Image.create_empty(SAMPLES + 1, model._parts.size() * 3, false, Image.FORMAT_RGBAF)
		period = _full_rig(model, image)
	elif model is AsterFlyingBug:
		wings = WINGS.bindings(model)
		period = 1.
	else:
		var tracks := {Kind.GROUND: 6 if _passengers else 4, Kind.SHOOTER: 5, Kind.RAM: 7, Kind.CATAPULT: 6, Kind.TANK: 7, Kind.SUPER_TANK: 11}
		image = _poses(model, tracks[model.kind])
		period = model._run_clip.length
	var frames := image.get_data().to_float32_array() if image else PackedFloat32Array()
	return _pool.species_rig(model.kind, frames, trees, boxes, names, organs, SAMPLES, period, sockets, wings)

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
	if material.shader != FAN and material.shader != MEMBRANE:
		material.set_shader_parameter("occlusion", source.ao_texture)
		if material.shader != RUN:
			material.set_shader_parameter("packed_ao", source.ao_texture != null and source.ao_texture == source.roughness_texture)
	material.set_shader_parameter("metal", source.metallic)
	material.set_shader_parameter("gloss", source.metallic_specular)
	material.set_shader_parameter("rough", source.roughness)

# Compact the fixed index selection on the private descriptor. Source data,
# shadow proxies and the original meshes used by other cameras stay intact.
func _indexed(surface: Dictionary, indices: PackedByteArray) -> ArrayMesh:
	var copy := ArrayMesh.new()
	var desc := surface.duplicate()
	desc.erase("lods")
	desc.index_data = indices
	desc.index_count = indices.size() / 2
	_pool.compact_lod(desc)
	copy.set("_surfaces", [desc])
	return copy

const LOD_LIMITS := preload("res://scripts/swarm_lod.gd").LIMITS

# A reimport can change the vertex order or topology while retaining the
# same resource name. Only use the precomputed bounds on the exact streams.
func _bounds(mesh: ArrayMesh, surface: Dictionary, levels: Array) -> Dictionary:
	var data: Array = LOD_LIMITS.get(mesh.resource_name, [])
	if data.is_empty() or hash([surface.vertex_data, surface.index_data, levels]) != data[0]:
		return {}
	return data[1]

func _levels(mesh: ArrayMesh, bias: float, casts: bool, directional: bool, enclosed := false, report := false) -> Array:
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
	var savings := PackedInt32Array([0])
	var limits := _bounds(mesh, surface, levels)
	var edges := PackedFloat32Array()
	for j in range(0, levels.size(), 2):
		var indices: PackedByteArray = levels[j + 1]
		var copy := _indexed(surface, indices)
		if casts:
			# Shared shadow passes use the full imported silhouette, never
			# the subset facing the player.
			copy.shadow_mesh = _indexed(shadow, shadow.lods[j + 1])
		models.append(copy)
		savings.append(0)
		var edge := float(levels[j]) * bias
		var error := float(limits.get(1 + (j >> 1), 0.))
		if error > 0. and not edges.is_empty():
			edge = minf(edge, maxf(maxf(edge * .4, error), edges[-1] * 1.25))
		edges.append(edge)
		if directional or enclosed:
			var cuts: Array = _pool.facing_indices(vertices, indices, enclosed)
			if cuts.is_empty():
				return [] # No safe index layout. Keep the imported mesh.
			for subset: PackedByteArray in cuts:
				var removed := indices.size() - subset.size()
				if subset.is_empty() or removed == 0 or (enclosed and removed * 10 < indices.size()):
					models.append(copy)
					savings.append(0)
				else:
					var reduced := _indexed(surface, subset)
					reduced.shadow_mesh = copy.shadow_mesh
					models.append(reduced)
					savings.append(removed / 6)
	return [models, edges, savings] if report else [models, edges]

func _pages(model: AsterBug, count: int) -> bool:
	return _all_pages([model], PackedInt32Array([count]))

func _stream(streams: Dictionary, finishes: Dictionary, capacities: Array[int], visual: MeshInstance3D,
		amount: int, inside := false, distant := false) -> int:
	var mesh := visual.mesh
	var source := visual.get_active_material(0) as StandardMaterial3D
	var one_side := not inside and source.cull_mode == BaseMaterial3D.CULL_BACK and visual.transform.basis.determinant() > 0.
	var finish := [source, one_side]
	if not finishes.has(finish):
		var mat := ShaderMaterial.new()
		if source.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			if source.backlight_enabled:
				mat.shader = MEMBRANE
				mat.set_shader_parameter("transmitted", source.backlight)
			else:
				mat.shader = FAN
				mat.set_shader_parameter("veins", source.emission_texture)
				mat.set_shader_parameter("glow_tint", source.emission * source.emission_energy_multiplier)
			mat.set_shader_parameter("tint", source.albedo_color)
		else:
			mat.shader = SHELL if one_side else JOINT
		_finish(mat, source)
		finishes[finish] = mat
		_surfaces.append(mat)
	var shadow := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if distant else visual.cast_shadow
	var key := [mesh, finishes[finish], shadow, visual.lod_bias]
	if not streams.has(key):
		streams[key] = streams.size()
		capacities.append(0)
	var index: int = streams[key]
	capacities[index] += amount
	return index

func _attach_page(key: Array, batch: MultiMesh) -> void:
	var view := MultiMeshInstance3D.new()
	view.multimesh = batch
	view.material_override = key[1]
	view.cast_shadow = key[2]
	view.lod_bias = key[3]
	add_child(view)
	_batches.append(batch)

func _all_pages(models: Array, counts: PackedInt32Array) -> bool:
	var streams := {}
	var finishes := {}
	var capacities: Array[int] = []
	var pieces := PackedInt32Array()
	var alternates := PackedInt32Array()
	var casts := PackedByteArray()
	var pages := []
	for kind in models.size():
		var model := models[kind] as AsterBug
		if not model:
			continue
		for piece in model._parts:
			var visual := piece.visual
			pieces.append(_stream(streams, finishes, capacities, visual, counts[kind]))
			var alternate := 0
			if model is AsterSpecialBug and visual in model._limb_meshes:
				alternate = 1 + _stream(streams, finishes, capacities, visual, counts[kind], false, true)
			elif kind != Kind.GROUND and visual in model._shell_parts:
				alternate = -1 - _stream(streams, finishes, capacities, visual, counts[kind], true)
			alternates.append(alternate)
	# Both sides of a mirrored pair share the mesh and the stream. The
	# winding of each pose is encoded alongside the instance transform.
	var variants := []
	_stream_keys = streams.keys()
	for key in _stream_keys:
		var stream: int = streams[key]
		pages.append([])
		var shadow: bool = key[2] != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var translucent: bool = key[1].shader == FAN or key[1].shader == MEMBRANE
		# Two-sided reductions are restricted to opaque non-casters. Keep the
		# complete mirrored shader and let native code certify each LOD.
		var enclosed: bool = not shadow and key[1].shader == JOINT
		casts.append(int(shadow) | (2 if translucent else 0) | (4 if enclosed else 0))
		var levels := _levels(key[0], key[3], shadow, key[1].shader == SHELL, enclosed, true)
		variants.append(levels)
		# Warm the initial occupants and a few possible LOD splits. The pool
		# adds pages when the actual distribution (including corpses) grows.
		var amount := capacities[stream]
		var reserve := mini(3, amount - 1) if not levels.is_empty() else 0
		for i in maxi(1, ceili(float(amount) / PAGE) + reserve):
			var batch := MultiMesh.new()
			batch.transform_format = MultiMesh.TRANSFORM_3D
			batch.use_colors = true
			batch.mesh = key[0]
			batch.instance_count = PAGE
			# Keep the CPU mirror from the start. In Godot 4.7 a change
			# of mesh otherwise reads the instance buffer back from Metal.
			batch.set_instance_transform(0, Transform3D.IDENTITY)
			batch.visible_instance_count = 0
			_attach_page(key, batch)
			pages[stream].append(batch)
	_parts = pieces.size()
	if not _pool.view_setup(pages, pieces, casts, PAGE, alternates):
		return false
	for i in variants.size():
		var lods: Array = variants[i]
		if lods.is_empty():
			continue
		if not _pool.view_lods(i, lods[0], lods[1], lods[2]):
			return false
	return _cluster(16., true)

# Local shadow maps see whole MultiMesh bounds. Keep opaque pages close
# spatially without changing any light, casting policy or selected LOD.
func _cluster(cell: float, lamps: bool) -> bool:
	var spots := PackedVector3Array()
	if lamps:
		for fixture in _daylight._fixtures:
			var spot := fixture as SpotLight3D
			if not spot or not spot.shadow_enabled or not spot.is_visible_in_tree() or spot.spot_angle >= 89.:
				continue
			var axes := spot.global_basis.orthonormalized()
			var tangent := tan(deg_to_rad(maxf(.01, spot.spot_angle)))
			spots.append(spot.global_position)
			spots.append(-axes.z * spot.spot_range)
			spots.append(axes.x / tangent)
			spots.append(axes.y / tangent)
			if spots.size() == 64:
				break
	return _pool.view_lights(cell, spots)

func render_parts(camera: Camera3D) -> void:
	var planes: Array[Plane] = []
	var transform := Transform3D.IDENTITY
	if camera:
		transform = camera.get_camera_transform()
		planes = camera.get_frustum()
	var casts: bool = _daylight._quality != AsterGraphics.Quality.LOW
	var pixel := 0.
	var scale_3d := 1.
	if camera and camera.projection == Camera3D.PROJECTION_PERSPECTIVE:
		var viewport := camera.get_viewport()
		var width := viewport.get_visible_rect().size.x
		if width > 0. and viewport.debug_draw != Viewport.DEBUG_DRAW_DISABLE_LOD:
			var projection := camera.get_camera_projection()
			pixel = 2. * viewport.mesh_lod_threshold / (projection.x.x * width)
			if not casts and is_equal_approx(viewport.mesh_lod_threshold, AsterGraphics.LOD_THRESHOLD[AsterGraphics.Quality.LOW]):
				scale_3d = clampf(viewport.scaling_3d_scale, .55, 1.)
	if not _pool.render_parts(transform, planes, casts, pixel, scale_3d):
		push_error("Invalid swarm render batch")
	var added: Array = _pool.view_growth()
	for i in range(0, added.size(), 2):
		_attach_page(_stream_keys[added[i]], added[i + 1])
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
		if _pool == null or surface.shader == FAN or surface.shader == MEMBRANE:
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
