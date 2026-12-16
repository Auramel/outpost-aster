extends SceneTree

const GAME := preload("res://scenes/outpost.tscn")
var _game: Node
var _camera: Camera3D
var _destination: String
var _capture_failed := false

func _initialize() -> void:
	call_deferred(&"_review")

func _review() -> void:
	var arguments := OS.get_cmdline_user_args()
	var output_index := arguments.find("--capture-dir") + 1
	_destination = arguments[output_index] if output_index > 0 and output_index < arguments.size() else OS.get_temp_dir()
	var error := DirAccess.make_dir_recursive_absolute(_destination)
	if error != OK:
		printerr("Cannot create capture directory: ", error_string(error))
		quit(1)
		return

	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	seed(723)
	_game = GAME.instantiate()
	_game.balance = _game.balance.duplicate()
	_game.balance.initial_turrets = PackedInt32Array([10, 3, 4, 4])
	root.add_child(_game)
	if "--validate-package" in arguments and not _validate_contact_maps():
		quit(1)
		return
	_game.process_mode = Node.PROCESS_MODE_DISABLED
	_game.hud.hide()
	_camera = Camera3D.new()
	root.add_child(_camera)
	_camera.far = _game.player.eye.far
	_game.daylight.set_clock(385.0 if "--night" in arguments else AsterDaylight.LIGHT_NIGHT_LENGTH * 0.5)

	# Review the real gate, firing bays and active mounts without overlay UI.
	_camera.fov = 70.0
	_frame(Vector3(-7.6, 6.3, 26.0), Vector3(0, 4.65, 12.0))
	await _capture("01-fortifications")
	var turret := _game.turrets[0] as AsterTurret
	var mount := turret.global_position
	_frame(mount + Vector3(-3.55, 1.65, 4.85), mount + Vector3(0.10, 0.88, 0.0))
	await _capture("02-turret-base")
	for tuning: AsterTurretTuning in _game.turret_tunings:
		for path in range(tuning.path_count()):
			for level in range(tuning.level_cap(path)):
				tuning.apply_upgrade(path)
	await _capture("03-turret-max")

	var lineup: Array[AsterBug.Kind] = [AsterBug.Kind.GROUND, AsterBug.Kind.FLYER, AsterBug.Kind.RAM]
	for index in range(lineup.size()):
		var x := (float(index) - 1.0) * 2.45
		var point := Vector3(x, AsterTerrain.surface_height(x, 21.65), 21.65)
		if lineup[index] == AsterBug.Kind.FLYER:
			point.y += 0.48
		var bug: AsterBug = _game.assault.spawn_enemy(point, lineup[index])
		bug.rotation.y = PI - .34
	_frame(Vector3(-2.10, 1.36, 27.1), Vector3(0, .84, 21.65))
	await _capture("04-beetles")

	var player: AsterPlayer = _game.player
	player.rotation.y = PI - .27
	player.eye.rotation.x = -.12
	player.eye.make_current()
	await _capture("05-carbine")
	quit(1 if _capture_failed else 0)

func _validate_contact_maps() -> bool:
	var checked := 0
	for part: StringName in AsterModels.PARTS:
		var source := load(AsterModels.PARTS[part]) as PackedScene
		if source.resource_path.get_base_dir().get_file() != "priority_1":
			continue
		var mesh := AsterModels._get_mesh(part)
		for surface in range(mesh.get_surface_count()):
			var material := mesh.surface_get_material(surface) as StandardMaterial3D
			if not material.ao_enabled or not material.ao_on_uv2 or material.ao_texture == null:
				printerr("Missing contact AO on ", part, " surface ", surface)
				return false
		checked += 1
	print("ASTER REVIEW contact AO ", checked, " GLBs")
	return checked > 0

func _frame(eye: Vector3, target: Vector3) -> void:
	_camera.position = eye
	_camera.look_at(target)
	_camera.make_current()

func _capture(label: String) -> void:
	for frame in range(3):
		await process_frame
		RenderingServer.force_draw(false)
	var filename := _destination.path_join(label + ".png")
	var frame := root.get_texture().get_image()
	var result := frame.save_png(filename)
	_capture_failed = _capture_failed or result != OK
	print("ASTER REVIEW ", label, " ", frame.get_size(), " ", error_string(result))
