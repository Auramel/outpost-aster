extends "res://tests/horde_field.gd"

# Launch with hq8_stress.py after native integration. This is a separate
# population fixture, never a request to resize a campaign wave.
var count := 0
var trial := false
var report := {}

func _run() -> void:
	count = int(_arg("--count", "0"))
	mode = _arg("--test", "")
	trial = "--trial" in args
	out = ProjectSettings.globalize_path(_arg("--out", "")).simplify_path()
	var prefix := ProjectSettings.globalize_path("res://.tools/tmp/hq8-stress/").trim_suffix("/") + "/"
	if count not in [2500, 5000, 10000] or mode not in ["cpu", "battle"] or "--automated" not in args \
			or not out.begins_with(prefix) or not out.ends_with(".json") or "--guarded" not in args \
			or (mode == "cpu") != (DisplayServer.get_name() == "headless") or Engine.time_scale != 1. \
			or Engine.physics_ticks_per_second != HZ or "--fixed-fps" in OS.get_cmdline_args():
		quit(2)
		return
	AsterSettings.config_path = out.get_basename() + ".cfg"
	started = Time.get_ticks_usec()
	report = {"mode":mode, "requested":count, "trial":trial, "seed":key, "version":Engine.get_version_info().string,
		"cpu":OS.get_processor_name(), "debug":OS.is_debug_build(), "errors":errors}
	if not ClassDB.class_exists(&"AsterGroundSpacing"):
		errors.append("native class missing")
	elif mode == "cpu":
		_cpu()
	else:
		await _battle()
		if is_instance_valid(game):
			current_scene = null
			game.free()
		elif is_instance_valid(eye):
			eye.free()
		for i in 6:
			await process_frame
	if mode == "cpu" and is_instance_valid(eye):
		eye.free()
	report.wall_s = (Time.get_ticks_usec() - started) * .000001
	report.orphans = Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	var stream := FileAccess.open(out, FileAccess.WRITE)
	if not stream:
		quit(2)
		return
	stream.store_string(JSON.stringify(report))
	stream.close()
	quit(int(not errors.is_empty()))

func _point(i: int) -> Vector3:
	# Same test pattern in both modes. Keep the whole width clear of flanks.
	var x := (i % 64 - 31.5) * 1.48
	var z := 34. + floori(i / 64.) * 1.45
	return Vector3(x, AsterTerrain.surface_height(x, z) + .025, z)

func _cpu() -> void:
	var grid = ClassDB.instantiate(&"AsterGroundSpacing")
	var points := PackedVector3Array()
	var ids := PackedInt64Array()
	var tanks := PackedByteArray()
	for i in count:
		points.append(_point(i))
		ids.append(i + 1)
		tanks.append(0)
	var timings := []
	var passes := 2 if trial else 13
	var checksum := Vector3.ZERO
	for cycle in passes:
		var begin := Time.get_ticks_usec()
		var epoch: int = grid.rebuild(points, ids, tanks, AsterAssault.CELL_SIZE, AsterAssault.SPACING, AsterAssault.TANK_SPACING)
		var mid := Time.get_ticks_usec()
		for i in count:
			var heading: Vector3 = grid.steer(points, epoch, ids[i], false, points[i], Vector3.FORWARD)
			checksum += heading
		var end := Time.get_ticks_usec()
		timings.append({"grid_us":mid - begin, "steer_us":end - mid, "pass_us":end - begin})
	report.warmup = timings.pop_front()
	report.passes = timings
	report.checksum = str(checksum)
	report.native = grid.counters()
	if not checksum.is_finite() or report.native.queries != count * passes or report.native.stale != 0:
		errors.append("incomplete spacing pass")

func _killed(bug: AsterBug) -> void:
	live.erase(bug.get_instance_id())

func _snapshot() -> Dictionary:
	var frustum := 0
	var clear := 0
	for bug in assault.enemies:
		if not live.has(bug.get_instance_id()):
			continue
		var point := bug.hit_point()
		if eye.is_position_in_frustum(point):
			frustum += 1
			if AsterArt.ray(game.get_world_3d(), EYE, point, AsterArt.SOLID | AsterArt.ACCESS).is_empty():
				clear += 1
	return {"live":live.size(), "frustum":frustum, "clear_of_static_cover":clear,
		"kills":game.kills, "clock":assault.elapsed, "members":assault.enemies.size()}

func _service_tick() -> void:
	for bot: AsterEngineer in game.engineering.robots:
		_service.assigned_ticks += int(is_instance_valid(bot.assignment))
		_service.working_ticks += int(bot.working and bot.hp > 0. and not bot.sand.down)
	for drone: AsterAmmoDrone in game.ammo_fleet.drones:
		_service.flight_ticks += int(drone.flight != AsterAmmoDrone.Flight.PARKED and not drone.sand.down)
		var id := drone.get_instance_id()
		var done := drone.flights_completed
		_service.deliveries += maxi(0, done - int(_delivered.get(id, 0)))
		_delivered[id] = done

func _battle() -> void:
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	await _native_setup()
	seed(key)
	game = preload("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	assault = game.assault
	assault._rng.seed = key
	assault._flyer_rng.seed = key + 1
	assault._special_rng.seed = key + 2
	event = assault.horde
	contact = INF
	defense = "full"
	game.add_child(eye)
	eye.global_position = EYE
	eye.rotation = Vector3(-.24, PI, 0)
	eye.fov = game.player.eye.fov
	eye.far = game.player.eye.far
	eye.make_current()
	if not root.has_focus():
		root.grab_focus()
	for frame in 30:
		await RenderingServer.frame_post_draw
	# macOS may still be transitioning from the previous fullscreen run.
	var deadline := Time.get_ticks_msec() + 5000
	while (not root.has_focus() or not _native_display().valid) and Time.get_ticks_msec() < deadline:
		await RenderingServer.frame_post_draw
	report.display = _native_display()
	report.focus = root.has_focus()
	if not report.display.valid or not report.focus or not RenderingServer.render_loop_enabled:
		errors.append("expected focused 3440x1440 High at 100%")
		return
	game.set_test_base()
	if game.turrets.size() + game.dreadnoughts.size() != game.turret_sites.size():
		errors.append("incomplete garrison")
		return
	report.fixture = "ground only, direct injection, full test garrison"
	report.visibility = "sampled at hit point, static cover only, other actors excluded"
	report.renderer = RenderingServer.get_current_rendering_method()
	report.gpu = RenderingServer.get_video_adapter_name()
	report.before_release = assault.enemies.size()
	var begin := Time.get_ticks_usec()
	# Direct injection above the match quota. Same setup, death and AI as
	# spawn_enemy(GROUND). No frame or physics step during injection.
	for i in count:
		var bug := AsterAssault.make_bug(Kind.GROUND)
		game.add_child(bug)
		bug.global_position = _point(i)
		bug.setup(game, Kind.GROUND, Vector2.ZERO)
		bug.died.connect(assault._remove_enemy)
		bug.died.connect(_killed)
		assault.enemies.append(bug)
		live[bug.get_instance_id()] = true
	assault._cluster_frame = -1
	issued = Vector2i(count, 0)
	report.spawn_s = (Time.get_ticks_usec() - begin) * .000001
	report.released = count
	report.peak_live = live.size()
	report.start = _snapshot()
	physics_frame.connect(_service_tick)
	var first := Time.get_ticks_usec()
	for frame in 2:
		await RenderingServer.frame_post_draw
	report.warmup_s = (Time.get_ticks_usec() - first) * .000001
	report.kills_before_window = game.kills
	var until := assault.elapsed + (.5 if trial else 4.)
	await _native_window(until)
	physics_frame.disconnect(_service_tick)
	report.finish = _snapshot()
	report.battle = _native_result
	for label in ["start", "end"]:
		if _native_result.has("window"):
			var sample: Dictionary = _native_result.window[label]
			sample.composition = sample.background
			sample.erase("background")
	report.native = assault._spacing.counters()
	if not _native_result.has("window") or _native_result.window.shots == 0 or report.native.queries == 0:
		errors.append("no measured gunfire or steering")
