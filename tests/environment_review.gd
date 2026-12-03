extends SceneTree

const OUTPOST := preload("res://scenes/outpost.tscn")
const SIZE := Vector2i(3440, 1440)
const CAMERAS := [
	["01_front_wall", Vector3(-2, 8.8, 29.0), Vector3(0, 3.8, 13.5)],
	["02_wall_walkway", Vector3(-10.8, 8.25, 10.1), Vector3(10, 6.7, 9.9)],
	["03_command_facade", Vector3(0.0, 2.4, 5.3), Vector3(0, 4.65, -12.0)],
	["04_dunes", Vector3(-48.0, 13.6, 73.3), Vector3(-40, 4.0, 103.4)],
	["05_rock_arches", Vector3(-36.0, 7.6, 132.0), Vector3(-31, 4.2, 155.0)],
	["06_cargo_gate", Vector3(61.5, 28, 54.0), Vector3(42, 4, 14)],
	["07_technical_sector", Vector3(31.3, 23.8, -24.0), Vector3(34, 3, -57.0)],
	["08_rear_roof", Vector3(-1.0, 29, -39.5), Vector3(0, 10, -5)],
	["09_canyon_horizon", Vector3(67.0, 6, 98.0), Vector3(86, 4.0, 136.0)],
	["11_warehouse", Vector3(3.55, 1.77, 1.65), Vector3(0.85, .62, -2.25)],
	["12_mounts", Vector3(-8.1, 4.95, 19.03), Vector3(-7.9, 3.15, 13.6)],
	["13_hospital", Vector3(-2.8, 1.7, -5.05), Vector3(-5.3, 1.1, -9.65)],
	["14_border_gate", Vector3(2.28, 2.2, 6.4), Vector3(0, 1.8, 12.5)],
]

var _game: Node
var _camera: Camera3D
var _output := ""
var _failed := false
var _shot_filter := ""
var _profile_views := false
var _metrics_only := false

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	_profile_views = "--profile-views" in args
	_metrics_only = "--metrics-only" in args
	var output_index := args.find("--capture-dir")
	if output_index < 0 or output_index + 1 >= args.size():
		printerr("Pass --capture-dir")
		quit(2)
		return
	_output = args[output_index + 1]
	var filter_index := args.find("--only-shot")
	if filter_index >= 0 and filter_index + 1 < args.size():
		_shot_filter = args[filter_index + 1]
	DirAccess.make_dir_recursive_absolute(_output)
	if DisplayServer.get_name() != "headless":
		await create_timer(.55).timeout
		await AsterDisplay.apply(root, AsterDisplay.Mode.BORDERLESS, SIZE)
		await create_timer(.45).timeout
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_size = SIZE
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	AsterSettings.frame_limit = 0
	AsterSettings.vsync = false
	seed(723)
	_game = OUTPOST.instantiate()
	root.add_child(_game)
	current_scene = _game
	_game.process_mode = Node.PROCESS_MODE_DISABLED
	_game.hud.hide()
	_game.player._weapon_slot.hide()
	_game.daylight.set_clock(143.0)
	_contract()
	if DisplayServer.get_name() == "headless":
		quit(0)
		return

	_camera = Camera3D.new()
	root.add_child(_camera)
	_camera.fov = _game.balance.hip_fov
	_camera.near = _game.player.eye.near
	_camera.far = _game.player.eye.far
	_camera.make_current()
	for shot in CAMERAS:
		_pose(shot[1], shot[2])
		await _capture(shot[0])
	var nest: Vector3 = _game.nests[4]
	_pose(nest + Vector3(6.7, 5.2, -8.7), nest + Vector3.UP * .12)
	await _capture("10_nest")
	var nest_detail: Vector3 = _game.nests[12]
	_pose(nest_detail + Vector3(-3.35, 4.7, -3.8), nest_detail + Vector3.UP * .05)
	await _capture("22_nest_detail")
	_pose(Vector3(0, 2.05, 5.1), Vector3(0, 3.1, -13.1))
	_game.daylight.set_clock(404.0)
	await _capture("15_night")
	_game.daylight.storm_strength = 1.0
	_game.daylight.set_clock(143.0)
	_pose(Vector3(-2, 8.8, 29.0), Vector3(0, 3.8, 13.5))
	await _capture("16_storm")
	_game.daylight.storm_strength = 0.0
	_game.daylight.set_clock(143.0)
	_pose(Vector3(-8.25, 3.2, 21), Vector3(-8.1, 2, 15.0))
	var wall: AsterStructure = _game.walls[7]
	wall.damage(wall.max_hp * .59, INF)
	await _capture("17_wall_damaged")
	wall.damage(wall.max_hp * 2.0, INF)
	await _capture("18_wall_breach")
	wall.repair(wall.max_hp)
	await physics_frame
	wall.tick(1.0 / 60.0)
	await _capture("19_wall_repaired")
	_pose(Vector3(2.8, 2.25, 6.9), Vector3(0.0, 1.81, 13.2))
	_game.gate.toggle_gate()
	for index in range(66):
		_game.gate.tick(1.0 / 60.0)
	await _capture("20_gate_open")
	_game.gate.toggle_gate()
	for index in range(66):
		_game.gate.tick(1.0 / 60.0)
	_pose(Vector3(.15, AsterCommandLift.FLOOR_Y + 1.64, -11.15), Vector3(.3, AsterCommandLift.FLOOR_Y + 1.27, -8.55))
	await _capture("21_command_interior")
	quit(1 if _failed else 0)

func _pose(eye: Vector3, at: Vector3) -> void:
	_camera.position = eye
	_camera.look_at(at)

func _capture(label: String) -> void:
	if not _shot_filter.is_empty() and not label.begins_with(_shot_filter):
		return
	for frame in range(4):
		await process_frame
		RenderingServer.force_draw(false)
	if _profile_views and label.left(2) in ["01", "02", "03", "07", "08", "09", "10", "15", "16"]:
		await _profile_view(label)
	if _metrics_only:
		return
	var image := root.get_texture().get_image()
	var status := image.save_png(_output.path_join(label + ".png"))
	_failed = _failed or status != OK or image.get_size() != SIZE
	print("ASTER CAPTURE ", label, " ", image.get_size(), " ", error_string(status))

func _profile_view(label: String) -> void:
	const SAMPLES := 90
	var times := PackedFloat64Array()
	var draw_calls := 0.0
	var primitives := 0.0
	var objects := 0.0
	for frame in range(24):
		await process_frame
		RenderingServer.force_draw(false)
	var since := Time.get_ticks_usec()
	var previous := since
	for frame in range(SAMPLES):
		await process_frame
		RenderingServer.force_draw(false)
		var present := Time.get_ticks_usec()
		times.append((present - previous) / 1000.0)
		previous = present
		draw_calls += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		primitives += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		objects += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)
	times.sort()
	print("ASTER CAMERA %s ms=%.2f median=%.2f p95=%.2f p99=%.2f calls=%.1f tris=%.0f objects=%.1f" % [
		label, (previous - since) / (1000.0 * SAMPLES), (times[44] + times[45]) / 2.0,
		times[85], times[89], draw_calls / SAMPLES, primitives / SAMPLES, objects / SAMPLES])

func _contract() -> void:
	var shapes: Array[String] = []
	for node: CollisionShape3D in _game.find_children("*", "CollisionShape3D", true, false):
		var body := node.get_parent() as CollisionObject3D
		if body == null or node.shape == null or _game.player.is_ancestor_of(node):
			continue
		var shape := node.shape
		var data: Variant
		if shape is BoxShape3D:
			data = shape.size
		elif shape is ConcavePolygonShape3D:
			var hash := HashingContext.new()
			hash.start(HashingContext.HASH_SHA256)
			hash.update(shape.get_faces().to_byte_array())
			data = hash.finish().hex_encode()
		elif shape is ConvexPolygonShape3D:
			data = str(shape.points)
		elif shape is CapsuleShape3D:
			data = Vector2(shape.radius, shape.height)
		elif shape is CylinderShape3D:
			data = Vector2(shape.radius, shape.height)
		elif shape is SphereShape3D:
			data = shape.radius
		else:
			data = shape.get_debug_mesh().get_aabb()
		shapes.append("%s %s %s %s %s" % [body.collision_layer, node.disabled, node.global_transform, shape.get_class(), data])
	shapes.sort()
	var data := {
		"layers_and_shapes": shapes, "nests": str(_game.nests),
		"warehouse": str(_game.supply.global_transform), "hospital": str(_game.field_hospital.global_transform),
		"terminals": _game.terminals.map(func(node: Node3D): return str(node.global_transform)),
		"mounts": _game.turret_sites.map(func(site: AsterTurretSite): return [site.type, site.ordinal, str(site.global_transform), str(site.service_point)]),
		"installed": _game.turrets.map(func(turret: AsterTurret): return str(turret.global_transform)),
		"dreadnoughts": _game.dreadnoughts.map(func(gun: AsterDreadnought): return str(gun.global_transform)),
	}
	var file := FileAccess.open(_output.path_join("contract.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(data, "\t", true))
	print("ASTER CONTRACT shapes=", shapes.size(), " nests=", _game.nests.size(), " sites=", _game.turret_sites.size())
