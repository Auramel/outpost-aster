extends SceneTree

const GAME := preload("res://scenes/outpost.tscn")
const MIB := 1048576.0
const PROFILE_SIZE := Vector2i(3440, 1440)
const Kind = AsterBug.Kind
const MIXED_GROUND := [Kind.GROUND, Kind.SHOOTER, Kind.GROUND, Kind.RAM, Kind.GROUND,
	Kind.SHOOTER, Kind.GROUND, Kind.TANK, Kind.GROUND, Kind.SHOOTER, Kind.GROUND, Kind.CATAPULT]
const MIXED_AIR := [Kind.FLYER, Kind.FLYER, Kind.KAMIKAZE, Kind.FLYER, Kind.TRANSPORTER]

var game: Node
var directory: String
var audio_capture: Node

func _initialize() -> void:
	call_deferred(&"_measure")

func _measure() -> void:
	var arguments := OS.get_cmdline_user_args()
	if "--target-viewport" in arguments:
		await AsterDisplay.apply(root, AsterDisplay.Mode.FULLSCREEN, PROFILE_SIZE)
		# Keep the renderer under the same explicitly checked load even when the OS changes the drawable asynchronously.
		root.content_scale_size = PROFILE_SIZE
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		print("ASTER DISPLAY mode=", root.mode, " size=", root.size, " screen=", AsterDisplay.screen_pixels(AsterDisplay.screen_id(root)))
	var mixed := "--mixed-beetles" in arguments
	var capture_audio := arguments.find("--capture-audio")
	directory = arguments[arguments.find("--capture-dir") + 1] if "--capture-dir" in arguments else OS.get_temp_dir()
	var quality_option := arguments.find("--graphics")
	if quality_option >= 0 and quality_option + 1 < arguments.size():
		AsterSettings.graphics_quality = arguments[quality_option + 1].to_int()
	var scale_option := arguments.find("--render-scale")
	if scale_option >= 0 and scale_option + 1 < arguments.size():
		AsterSettings.graphics_overrides = AsterGraphics.valid_overrides({&"scale": arguments[scale_option + 1].to_int()})
	var count_option := arguments.find("--stress-count")
	var requested := int(arguments[count_option + 1]) if count_option >= 0 and count_option + 1 < arguments.size() else -1
	game = GAME.instantiate()
	game.balance = game.balance.duplicate()
	if mixed:
		game.balance.drone_initial_count = game.balance.drone_limit
		game.balance.engineer_initial_count = game.balance.engineer_limit
	if "--metrics" in arguments:
		game.balance.first_storm_delay = Vector2(3600.0, 3600.0)
	if requested > 0:
		game.balance.active_limit = clampi(requested, 1, AsterAssault.GROUND_CAP)
	var max_all := "--all-turret-upgrades" in arguments
	if max_all or "--max-turrets" in arguments:
		game.balance.initial_turrets = PackedInt32Array([6, 3, 6, 6])
	root.add_child(game)
	if "--mute-audio" in arguments:
		AsterAudioMix.set_level(AsterAudioMix.MASTER, 0.0)
	if capture_audio >= 0 and capture_audio + 1 < arguments.size():
		audio_capture = load("res://tests/audio_capture.gd").new()
		root.add_child(audio_capture)
		audio_capture.start(arguments[capture_audio + 1])
	if max_all or "--max-turrets" in arguments:
		var families: Array = game.turret_tunings if max_all else [game.turret_tuning]
		for tuning: AsterTurretTuning in families:
			for path in range(tuning.path_count()):
				if tuning.type != AsterTurretTuning.Type.DREADNOUGHT and path == AsterTurretTuning.Path.SPECIAL_AMMO:
					continue
				for level in range(tuning.level_cap(path)):
					tuning.apply_upgrade(path)
		for mount: AsterTurret in game.turrets:
			mount.rounds = mount.capacity()
	if max_all or "--special-ammo" in arguments:
		for type in range(AsterTurretTuning.Type.DREADNOUGHT):
			game.turret_tunings[type].apply_upgrade(AsterTurretTuning.Path.SPECIAL_AMMO)
	if "--equipment" in arguments:
		for tuning: AsterTuning in [game.player.rifle_tuning, game.player.operator_tuning, game.player.repair_tuning]:
			for path in range(tuning.path_count()):
				for level in range(tuning.level_cap(path)):
					tuning.apply_upgrade(path)
	var assault: AsterAssault = game.assault
	var ground_count := assault.ground_cap()
	seed(723)
	assault._rng.seed = 723
	assault._flyer_rng.seed = 724
	assault._special_rng.seed = 725
	current_scene = game
	game.assault.set_physics_process(false)
	if "--metrics" in arguments:
		game.daylight.set_clock(384.0 if "--night" in arguments else 150.0)
	await create_timer(0.8).timeout
	if "--target-viewport" in arguments:
		var buffers: Dictionary = game.daylight.render_sample.last
		if buffers.get("viewport") != PROFILE_SIZE:
			printerr("ASTER RENDER expected GPU viewport ", PROFILE_SIZE, ", actual ", buffers)
			quit(1)
			return
		print("ASTER GPU BUFFERS ", buffers)
	if "--no-capture" not in arguments:
		await _capture("aster-preparation")
	game.assault.elapsed = game.balance.assault_ramp_time
	if "--night" in arguments:
		game.daylight.set_clock(384.0)
	game.core.hp = 30000
	game.core.max_hp = 30000
	for section: AsterStructure in game.walls:
		section.hp = 30000
		section.max_hp = 30000
	var turret: AsterTurret = game.turrets[0]
	game.player.global_position = turret.global_position - turret.facing * 1.60 + Vector3(1.05, 0.05, 0)
	var player: AsterPlayer = game.player
	player.rotation.y = PI + 0.25
	player.eye.rotation.x = -0.19
	if "--command-room" in arguments:
		player.global_position = Vector3(0, AsterCommandLift.FLOOR_Y + .06, -11.38)
		player.rotation.y = PI
		player.eye.rotation.x = -.028
	var count_by_kind := PackedInt32Array()
	count_by_kind.resize(Kind.size())
	const LANES := 18
	for index in range(assault.active_cap()):
		var flying := index >= ground_count
		var slot := index - ground_count if flying else index
		var lane := slot % LANES
		var row := floori(float(slot) / LANES)
		var angle := lerpf(-0.99, 0.99, (lane + 0.5) / LANES)
		var radius := 15.8 + row * 4.1 + randf_range(-0.62, 0.62)
		var at := Vector3(
			sin(angle) * radius + randf_range(-0.40, 0.40),
			5.6 + row * 0.9 if flying else 0.06,
			AsterTerrain.FRONT_Z + cos(angle) * radius * 0.84 + 4.35)
		var kind := AsterBug.Kind.FLYER if flying else AsterBug.Kind.GROUND
		if mixed:
			if flying:
				kind = MIXED_AIR[slot % MIXED_AIR.size()]
			elif slot == ground_count - 1:
				kind = Kind.SUPER_TANK
			else:
				kind = MIXED_GROUND[slot % MIXED_GROUND.size()]
		var bug := assault.spawn_enemy(at, kind)
		bug.hp = maxf(100000.0, bug.hp) if mixed else 10000.0
		count_by_kind[kind] += 1
	if mixed:
		print("ASTER MIXED ", count_by_kind)
		print("ASTER CAPACITY starting_enemies=", assault.enemies.size(),
			" | turrets=", game.turrets.size(), " | artillery=", game.dreadnoughts.size(),
			" | drone_slots=", game.balance.drone_initial_count, " | engineer_slots=", game.balance.engineer_initial_count,
			" | vsync=", DisplayServer.window_get_vsync_mode())
	game.player.hp = 30000
	if "--engage-logistics" in arguments:
		for index in game.ammo_fleet.drones.size():
			var mount: AsterTurret = game.turrets[index]
			mount.rounds = mini(mount.rounds, roundi(mount.capacity() * 0.25))
			game.ammo_fleet.drones[index].dispatch(mount)
		for index in game.engineering.robots.size():
			var wall: AsterStructure = game.walls[index]
			wall.hp *= 0.75
	game.assault.set_physics_process(true)
	await create_timer(1.7).timeout
	if "--no-capture" not in arguments:
		await _capture("aster-combat")
	await create_timer(1.0).timeout
	if "--barrage" in arguments:
		if not game.barrage.start(game.balance.barrage_price):
			printerr("ASTER RENDER artillery activation failed")
			quit(1)
			return
	if "--storm" in arguments:
		game.daylight._storm_wait = 0.0
		await create_timer(5.6).timeout
		if "--no-capture" not in arguments:
			await _capture("aster-sandstorm")
	var since := Time.get_ticks_usec()
	var previous := since
	var times := PackedFloat64Array()
	var metrics := Vector3.ZERO
	var measured := "--metrics" in arguments
	while Time.get_ticks_usec() - since < 10_000_000:
		if mixed:
			await RenderingServer.frame_post_draw
		else:
			await process_frame
		var current := Time.get_ticks_usec()
		times.append((current - previous) / 1000.0)
		previous = current
		if measured:
			metrics += _render_counts()
	var total := (previous - since) / 1_000_000.0
	var frame_count := times.size()
	times.sort()
	var measured_viewport: Vector2i = game.daylight.render_sample.last.get("viewport", root.size)
	print("ASTER RENDER ", measured_viewport, " | scale=", root.scaling_3d_scale, " | active=", game.assault.enemies.size(), " | frames=", frame_count, " | seconds=", total, " | fps=", frame_count / total, " | p95_ms=", times[floori(frame_count * 0.95) - 1], " | p99_ms=", times[floori(frame_count * 0.99) - 1], " | worst_ms=", times[frame_count - 1])
	if measured:
		_print_metrics(metrics / frame_count, times, total)
	if max_all or "--special-ammo" in arguments:
		var shots := PackedInt32Array([0, 0, 0, 0])
		for mount: AsterTurret in game.turrets:
			shots[mount.tuning.type] += mount.shots_fired
		print("ASTER RENDER special rounds by turret type=", shots)
	if "--barrage" in arguments:
		var salvos := 0
		for gun: AsterDreadnought in game.dreadnoughts:
			salvos += gun.shots_fired
		print("ASTER RENDER artillery salvos=", salvos)
	if audio_capture:
		audio_capture.stop()
	print("ASTER MIXER ", JSON.stringify(game.sound.stats), " | output_latency_ms=", AudioServer.get_output_latency() * 1000.0)
	print("ASTER AUDIO EVENTS ", JSON.stringify(game.sound.event_counts))
	if "--capture-tuning" in arguments:
		game.combat_points = 500
		player.global_position = game.tuning_terminal.global_position + game.tuning_terminal.global_basis.z * 1.9
		game.set_tuning(true)
		game.hud._tuning.select_armory(5)
		await _capture("aster-rifle-tuning")
		game.set_tuning(false)
		player.global_position = game.tuning_terminal.global_position + game.tuning_terminal.global_basis.z * 1.9
		game.set_tuning(true)
		await _capture("aster-turret-tuning")
		game.set_tuning(false)
	if measured:
		await _measure_lod()
	quit()

func _render_counts() -> Vector3:
	return Vector3(
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME))

func _print_metrics(counts: Vector3, times: PackedFloat64Array, total: float) -> void:
	var slow_count := maxi(1, ceili(times.size() * .01))
	var slow_time := 0.0
	for index in range(times.size() - slow_count, times.size()):
		slow_time += times[index]
	print("ASTER METRICS avg_ms=%.3f | low_1pct_fps=%.2f | draw_calls=%.1f | primitives=%.0f | objects=%.1f" % [
		total * 1000.0 / times.size(), 1000.0 * slow_count / slow_time, counts.x, counts.y, counts.z])
	print("ASTER MEMORY static_mib=%.1f | renderer_mib=%.1f | texture_mib=%.1f | buffer_mib=%.1f" % [
		Performance.get_monitor(Performance.MEMORY_STATIC) / MIB,
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / MIB,
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / MIB,
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED) / MIB])

func _measure_lod() -> void:
	game.process_mode = Node.PROCESS_MODE_DISABLED
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.far = game.player.eye.far
	camera.fov = game.player.eye.fov
	camera.position = Vector3(35.0, 24.0, 57.0)
	camera.look_at(Vector3(0, 2.8, 1.0))
	camera.make_current()
	await _lod_sample("normal")
	root.debug_draw = Viewport.DEBUG_DRAW_DISABLE_LOD
	await _lod_sample("disabled")

func _lod_sample(mode: String) -> void:
	for index in range(45):
		await RenderingServer.frame_post_draw
	var counts := Vector3.ZERO
	var since := Time.get_ticks_usec()
	const FRAMES := 70
	for index in range(FRAMES):
		await RenderingServer.frame_post_draw
		counts += _render_counts()
	counts /= FRAMES
	var frame_ms := (Time.get_ticks_usec() - since) / (1000.0 * FRAMES)
	print("ASTER LOD %s | avg_ms=%.3f | draw_calls=%.1f | primitives=%.0f" % [mode, frame_ms, counts.x, counts.y])

func _capture(label: String) -> void:
	await RenderingServer.frame_post_draw
	var graphic := root.get_texture().get_image()
	var path := directory.path_join(label + ".png")
	var status := graphic.save_png(path)
	print("ASTER CAPTURE ", path, " ", graphic.get_size(), " ", status)
