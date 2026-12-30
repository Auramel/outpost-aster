extends SceneTree

# Standalone diagnostic. Run on Metal with --script tests/swarm_occlusion.gd
# -- --automated --swarm-battle --battle-measure --battle-1500 --air-steady
# Add --mask-observe for an unobstructed observation point, --mask-zoom
# for a narrow lens and heat, --mask-casters for local shadow partitions.
# Timings below are paused-frame medians, never live FPS. Only grouping
# changes between the two runs. Keep camera, lights, LODs and poses fixed.

class Trial extends "res://scripts/swarm_battle.gd":
	const SNAPSHOT := preload("res://tests/swarm_depth.gd")
	const INTERVALS := [240, 720]
	var sampling := false
	var sample_index := 0
	func _process(dt: float) -> void:
		super._process(dt)
		if measured and sample_index < INTERVALS.size():
			Engine.max_physics_steps_per_frame = clampi(WARM + INTERVALS[sample_index] - step, 1, 8)

	func _drawn() -> void:
		if sampling or not active:
			return
		if sample_index < INTERVALS.size() and step >= WARM + INTERVALS[sample_index]:
			sampling = true
			get_tree().paused = true
			_sample.call_deferred()
			return
		super._drawn()

	func _read() -> PackedFloat32Array:
		var world := game.find_children("*", "WorldEnvironment", true, false)[0] as WorldEnvironment
		var compositor := world.compositor
		var original := compositor.compositor_effects
		var with_snapshot := original.duplicate()
		var capture := SNAPSHOT.new()
		capture.size = SIZE
		with_snapshot.append(capture)
		compositor.compositor_effects = with_snapshot
		for i in 60:
			await RenderingServer.frame_post_draw
			if capture.finished:
				break
		compositor.compositor_effects = original
		return capture.captured

	func _cost(label: String, moving := false) -> void:
		var times := PackedFloat64Array()
		var casters := []
		if moving:
			for page in view.get_children():
				if page is MultiMeshInstance3D and page.visible and page.cast_shadow and page.multimesh.visible_instance_count > 0:
					casters.append([page.multimesh.get_rid(), page.multimesh.custom_aabb])
		var before := Time.get_ticks_usec()
		var short := "--mask-quick" in args
		for i in (5 if short else 29):
			# Resubmit the identical camera-space content. The explicit
			# AABB notification prevents local shadow map caching on pause.
			for page in casters:
				RenderingServer.multimesh_set_custom_aabb(page[0], page[1])
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_usec()
			if i >= (2 if short else 10):
				times.append((now - before) * .001)
			before = now
		times.sort()
		var viewport := get_viewport()
		print("OCC COST ", step - WARM, " ", label, " ms=", times[times.size() / 2],
			" calls=", viewport.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
			" visible=", viewport.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME),
			" shadows=", viewport.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME))

	# Godot sums automatic levels only once per page. Count the indices
	# selected by the imported screen-space thresholds per visible instance.
	func _geometry(pages: Array, camera: Camera3D) -> void:
		var eye := camera.get_camera_transform()
		var projection := camera.get_camera_projection()
		var pixel := camera.get_viewport().mesh_lod_threshold / (projection.x.x * SIZE.x * .5)
		var totals := {"parts":0, "pages":0, "opaque":0, "wings":0, "shadow":0, "outside":0}
		var cache := {}
		var frustum := camera.get_frustum()
		for node: MultiMeshInstance3D in pages:
			var batch := node.multimesh
			var n := batch.visible_instance_count
			if n <= 0:
				continue
			var box := node.global_transform * batch.custom_aabb
			var distance := ((box.get_center() - eye.origin).abs() - box.size * .5).max(Vector3.ZERO).length()
			var outside := false
			for plane in frustum:
				if plane.distance_to(box.get_center()) > plane.normal.abs().dot(box.size) * .5:
					outside = true
					break
			var casting := node.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var shader := (node.material_override as ShaderMaterial).shader
			var wings := shader == VIEW.FAN or shader == VIEW.MEMBRANE
			var mesh := batch.mesh as ArrayMesh
			if not cache.has(mesh):
				var surface: Dictionary = mesh.get("_surfaces")[0]
				var proxy: Dictionary = mesh.shadow_mesh.get("_surfaces")[0] if mesh.shadow_mesh and shader == VIEW.SHELL else surface
				cache[mesh] = [surface, proxy]
			var source: Dictionary = cache[mesh][0]
			var shadow: Dictionary = cache[mesh][1]
			var lods: Array = source.get("lods", [])
			var indices: PackedByteArray = source.index_data
			var proxy_indices: PackedByteArray = shadow.index_data
			for j in range(0, lods.size(), 2):
				if lods[j] * node.lod_bias > pixel * distance:
					break
				indices = lods[j + 1]
				proxy_indices = shadow.lods[j + 1]
			var stride := 6 if source.vertex_count < 65536 else 12
			var triangles := indices.size() / stride
			totals.pages += 1
			totals.parts += n
			if casting:
				totals.shadow += n * (proxy_indices.size() / (6 if shadow.vertex_count < 65536 else 12))
			if outside:
				totals.outside += n * triangles
				continue
			if wings:
				totals.wings += n * triangles
				continue
			totals.opaque += n * triangles
		print("OCC GEOMETRY ", step - WARM, " ", JSON.stringify(totals), " ", pool.view_metrics())

	func _casters(camera: Camera3D, cell: int, lamps: bool) -> void:
		if not view._cluster(cell, lamps):
			_fail("light grouping")
			return
		view.render_parts(camera)
		var label := "cluster%d-%d" % [cell, int(lamps)]
		print("OCC PARTITIONS ", label, " ", pool.view_metrics())
		await _cost(label, true)
		_save(label)

	func _save(tag: String) -> void:
		var folder := OS.get_environment("ASTER_MARCH_DIR")
		if folder.is_empty():
			return
		var file := folder.path_join("%s-%s.png" % [step-WARM, tag])
		var image := get_window().get_texture().get_image()
		if image.get_size() != SIZE or image.save_png(file) != OK:
			_fail("capture " + file)

	func _pair(camera: Camera3D, tag: String, geometry: bool) -> void:
		view._cluster(0., false)
		view.render_parts(camera)
		await _cost(tag + "-before")
		_save(tag + "-before")
		var depth := await _read()
		if depth.size() != SIZE.x * SIZE.y:
			_fail("missing depth")
			return
		var central := []
		for x in [1, 2, 3, 4, 5, 6, 7]:
			var z := depth[SIZE.y / 2 * SIZE.x + x * SIZE.x / 8]
			central.append(snappedf(camera.near * camera.far / (camera.near + z * (camera.far-camera.near)), .01))
		print("OCC SURFACE ", tag, " mask=", camera.cull_mask, " eye=", camera.global_position, " depth=", central)
		var originals := pool.view_metrics()
		view._cluster(16., true)
		view.render_parts(camera)
		await _cost(tag + "-after")
		_save(tag + "-after")
		var changed := await _read()
		var submitted := pool.view_metrics()
		print("OCC CULL ", tag, " ", submitted)
		if submitted.parts != originals.parts:
			_fail("lost instance")
			return
		view._cluster(0., false)
		view.render_parts(camera)
		await _cost(tag + "-repeat")
		_save(tag + "-repeat")
		var restored := await _read()
		print("OCC DEPTH ", tag, " equal=", depth == changed, " repeat=", depth == restored)
		if changed.size() != depth.size() or restored.size() != depth.size() or depth != changed and depth == restored:
			_fail("opaque surface changed")
			return
		if geometry:
			var pages := []
			for node in view.get_children():
				if node is MultiMeshInstance3D and node.multimesh in view._batches and node.multimesh.visible_instance_count > 0:
					pages.append(node)
			if "--mask-casters" in args:
				await _cost("dynamic", true)
				_save("dynamic")
				await _casters(camera, 16, false)
				await _casters(camera, 8, false)
				await _casters(camera, 0, true)
				await _casters(camera, 16, true)
				view._cluster(0., false)
				view.render_parts(camera)
				await _cost("dynamic-repeat", true)
				_save("dynamic-repeat")
			_geometry(pages, camera)

	func _sample() -> void:
		var camera := get_viewport().get_camera_3d()
		if step != WARM + INTERVALS[sample_index] or pending != 1500 or not get_viewport().use_occlusion_culling:
			_fail("unexpected occlusion fixture")
			return
		var mask := camera.cull_mask
		var fov := camera.fov
		var fixed := camera.global_transform
		if "--mask-observe" in args:
			var eye: Camera3D = game.player.eye
			camera.cull_mask = eye.cull_mask
			camera.global_position = Vector3(0, 12.65, 16.25)
		if camera.cull_mask != game.player.eye.cull_mask:
			await _pair(camera, "bench", false)
		camera.cull_mask = game.player.eye.cull_mask
		await _pair(camera, "operator", true)
		if "--mask-zoom" in args and sample_index == 1:
			camera.fov = 18.
			await _pair(camera, "zoom", false)
			view.thermal(ShaderMaterial.new())
			camera.fov = 43.
			await _pair(camera, "thermal", false)
			view.thermal(null)
			camera.fov = fov
		camera.global_transform = fixed
		camera.cull_mask = mask
		view._cluster(16., true)
		view.render_parts(camera)
		sample_index += 1
		if sample_index == INTERVALS.size():
			active = false
			get_tree().paused = false
			_shutdown.call_deferred()
		else:
			sampling = false
			get_tree().paused = false

func _initialize() -> void:
	_begin.call_deferred()

func _begin() -> void:
	var probe := Trial.new()
	if probe.headless or not probe.bench or not probe.full_native or "--air-steady" not in probe.args:
		probe.free()
		printerr("Needs Metal or Vulkan, --swarm-battle --battle-measure --battle-1500 --air-steady")
		quit(1)
		return
	root.add_child(probe)
	current_scene = probe
