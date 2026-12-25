extends SceneTree
# --fixed-fps 60 --script tests/command_recon.gd -- --automated --settings-file <profile>
# Optional --film --capture-dir <existing project directory> requires a graphical renderer.

const Config := preload("res://scripts/fleet_config.gd")
const Ship := preload("res://scripts/recon_flight.gd")
const Phase := Ship.Phase
const Scene := preload("res://scenes/outpost.tscn")
const DT := 1.0 / 60.0
const POINT := Vector2(0, 76)
var game: Node
var recon: Node
var ship: Ship
var pilot: AsterPlayer
var checks := 0
var failures := 0
var _dir := ""

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	seed(10487)
	var args := OS.get_cmdline_user_args()
	if args.has("--film") and args.has("--capture-dir") and DisplayServer.get_name() != "headless":
		_dir = args[args.find("--capture-dir") + 1]
	AsterSettings.config_path = args[args.find("--settings-file") + 1] if args.has("--settings-file") else OS.get_temp_dir().path_join("aster-recon-%s.cfg" % OS.get_process_id())
	if args.has("--native-wide"):
		root.content_scale_size = Vector2i(3440, 1440)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	elif not _dir.is_empty():
		root.content_scale_size = Vector2i(1920, 1080)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	game = Scene.instantiate()
	game.balance = game.balance.duplicate()
	root.add_child(game)
	current_scene = game
	recon = game.recon
	ship = recon.flight
	pilot = game.player
	game.set_physics_process(false)
	pilot.set_physics_process(false)
	game.assault.set_physics_process(false)
	await physics_frame
	await physics_frame
	await _cctv()
	await _patrol()
	await _optics()
	await _track()
	await _weather()
	game.set_tuning(false)
	_flyby()
	current_scene = null
	game.free()
	for tick in 8:
		await process_frame
		OS.delay_msec(15)
	print("ASTER RECON checks=", checks, " failures=", failures)
	quit(int(failures > 0))

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)

func _measure(label: String, preview: bool) -> void:
	if not OS.get_cmdline_user_args().has("--measure"):
		return
	var samples := PackedFloat64Array()
	var draw_calls := 0.0
	var triangles := 0.0
	var start := 0
	var total := 0.0
	for tick in 240:
		if preview:
			recon.tick(DT)
		await process_frame
		var now := Time.get_ticks_usec()
		if tick >= 60:
			var dt := (now - start) * .001
			samples.append(dt)
			total += dt
			draw_calls += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
			triangles += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		start = now
	samples.sort()
	var n := samples.size()
	print("ASTER CAMERA ", label, " ", JSON.stringify({
		"gpu": RenderingServer.get_video_adapter_name(), "size": str(root.size),
		"vsync": DisplayServer.window_get_vsync_mode(), "quality": AsterSettings.graphics_quality,
		"scale": root.scaling_3d_scale, "samples": n, "fps": 1000. * n / total,
		"1pct": 2000. / (samples[-1] + samples[-2]),
		"p95_ms": samples[ceili(.95 * n) - 1], "p99_ms": samples[ceili(.99 * n) - 1],
		"max_ms": samples[-1], "draw_calls": draw_calls / n, "primitives": triangles / n,
		"video_bytes": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED),
		"ram_bytes": Performance.get_monitor(Performance.MEMORY_STATIC),
		"thumbnail_updates": recon.station.frames
	}))

func _capture(tag: String) -> void:
	if _dir.is_empty():
		return
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	var filename := _dir.path_join(tag + ".png")
	_check(root.get_texture().get_image().save_png(filename) == OK, "saved " + tag)
	print("Captured ", filename)

func _stand(point: Vector3, focus: Vector3) -> void:
	pilot.position = point
	pilot.eye.look_at(focus)
	pilot.interaction.refresh()

func _cctv() -> void:
	var rack = recon.station
	_check(game.find_child("OpsRoom_Telemetry*", true, false) == null, "old cabinet, stools and collision bodies removed")
	_check(rack.previews.size() == 6 and not recon.open_station(), "six feeds and no remote access from spawn")
	for z in [1.47, 2.69, 3.91, 5.13]:
		var hit := AsterArt.ray(game.get_world_3d(), Vector3(11, 17.2, z), Vector3(9.7, 17.2, z), AsterArt.SOLID)
		_check(hit.is_empty(), "old telemetry rear case and vent removed at z=%.2f" % z)
	_stand(Vector3(14.8, 16.23, 3.98), rack.global_position)
	await physics_frame
	var previous := root.get_camera_3d()
	for i in 6:
		recon.tick(.16)
		await process_frame
	_check(rack.frames == 6, "one staggered refresh per interval")
	_check(pilot.interaction.usable == rack, "station wins at display under reticle")
	await _capture("rack")
	if not _dir.is_empty():
		_stand(Vector3(14.8, 16.23, 1.0), rack.global_position)
		await _capture("rack_side")
		_stand(Vector3(10.60, 16.23, .95), Vector3(9.81, 16.97, 3.25))
		await _capture("rack_back")
		_stand(Vector3(14.8, 16.23, 3.98), rack.global_position)
	await _measure("rack_frozen", false)
	await _measure("rack_live", true)
	var frame_total: int = rack.frames
	var bug: AsterBug = game.assault.spawn_enemy(Vector3(0, 0, 28))
	bug.set_physics_process(false)
	pilot.interaction.start()
	pilot.interaction.tick(.10)
	_check(recon.active and not recon.scouting and not game.paused and pilot.view.remote, "E opens full screen without pausing")
	for index in 6:
		recon.switch_to(index)
		recon.tick(.16)
		_check(root.get_camera_3d() == recon.camera and recon.channel == index, "one live viewport, channel %d" % index)
		await _capture("camera_%d" % (index + 1))
	await _measure("full_field", true)
	_check(not recon.thermal and recon.feed._optics.is_visible_in_tree() and not bug._thermal, "base cameras start in optical mode")
	recon.feed._optics.pressed.emit()
	for index in 6:
		recon.switch_to(index)
		await process_frame
		_check(recon.feed.thermal.is_visible_in_tree() and not game.film.visible and bug._thermal and not pilot.thermal_enabled
			and recon.feed._optics.text.begins_with("Оптика"), "thermal follows base channel %d without a visor upgrade" % index)
		if index == 4:
			await _capture("camera_thermal")
	var thermal_key := InputEventAction.new()
	thermal_key.action = &"thermal"
	thermal_key.pressed = true
	root.push_input(thermal_key)
	_check(not recon.thermal and not bug._thermal and not recon.feed.thermal.visible and game.film.visible, "base hotkey restores ordinary materials")
	recon.feed._optics.pressed.emit()
	_check(rack.frames == frame_total, "rack sleeps while full view is active")
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	root.push_input(esc)
	await process_frame
	_check(not recon.active and not pilot.view.remote and not game.tuning_open and root.get_camera_3d() == previous, "Esc restores camera")
	_check(not bug._thermal and not pilot.thermal_enabled, "leaving a hot feed preserves a cold visor")
	pilot.eye.look_at(pilot.eye.global_position + Vector3.RIGHT)
	recon.tick(.16)
	_check(rack.frames == frame_total, "looking away disables miniature feeds")
	pilot.view.toggle()
	await physics_frame
	var before := root.get_camera_3d()
	pilot.operator_tuning.apply_upgrade(AsterPlayerTuning.Path.THERMAL)
	pilot.thermal_enabled = true
	await process_frame
	_check(recon.open_station(), "station accepts the shoulder view")
	await process_frame
	_check(recon.thermal and bug._thermal and not game.hud._thermal_view.visible, "station retains its mode with a hot visor")
	recon.feed._optics.pressed.emit()
	_check(not bug._thermal and pilot.thermal_enabled, "ordinary station picture independent of a hot visor")
	game.set_tuning(false)
	await process_frame
	await process_frame
	_check(game.hud._thermal_view.is_visible_in_tree() and bug._thermal, "visor restored after closing ordinary station feed")
	pilot.thermal_enabled = false
	bug.damage(99999., Vector3.INF, Vector3.UP, 99999.)
	_check(not recon.active and root.get_camera_3d() == before and not pilot.view.remote, "external close restores chosen view")
	pilot.view.toggle()

func _open_map() -> void:
	var table: Node3D = game.command_lift.room.table
	_stand(table.global_position + Vector3(0, -.92, -1.76), table.global_position)
	game.set_tuning(true, AsterTuningPanel.Page.MAP)
	_check(game.map_open(), "map can still open at the original table")
	game.hud._command_panel._switch_support(2)

func _patrol() -> void:
	_check(not recon.purchase() and not recon.assign(POINT), "commands require tactical map")
	_open_map()
	game.combat_points = Config.PRICE - 1
	_check(not recon.purchase(), "insufficient funds")
	game.combat_points += 1
	_check(recon.purchase() and game.combat_points == 0 and not recon.purchase(), "paid once, no duplicate aircraft")
	_check(not recon.open_scout() and not recon.assign(Vector2(230, 900)), "grounded camera and external coordinates rejected")
	var panel = game.hud._command_panel
	recon.panel._point.pressed.emit()
	panel._set_point(POINT)
	recon.panel._point.pressed.emit()
	_check(ship.destination == POINT and ship.phase == Phase.CLIMB and not panel._map.targeting, "confirm a real map selection")
	game.set_tuning(false)
	var before := ship.position
	game.set_paused(true)
	recon.tick(3)
	game.set_paused(false)
	_check(ship.position == before, "pause freezes flight")
	var transit := 0.
	for i in 110:
		recon.tick(.1)
		if ship.phase == Phase.TRANSIT:
			transit = maxf(transit, ship.motion.length())
		elif ship.phase == Phase.PATROL:
			break
	# Measure a full patrol step after the approach ends at the orbit boundary.
	recon.tick(.1)
	recon.tick(.1)
	_check(is_equal_approx(transit, 44.), "transit remains 44 m/s")
	_check(absf(ship.motion.length() - 6.) < .001, "patrol remains 6 m/s")
	_check(ship.phase == Phase.PATROL and ship.position.y == Config.PATROL_HEIGHT, "flies autonomously after map exit")
	var range_m := Vector2(ship.position.x, ship.position.z).distance_to(POINT)
	_check(absf(range_m - Config.PATROL_RADIUS) < .02, "orbital radius")
	_open_map()
	await _capture("scout_map")
	_check(recon.open_scout(), "map to sensor")
	_check(not recon.thermal and not recon.feed.thermal.visible, "scout still starts in optical mode")
	await process_frame

func _optics() -> void:
	var lens: Camera3D = recon.sensor
	_check(Config.PATROL_RADIUS == 96. and Config.PATROL_HEIGHT == 58., "wider patrol, same altitude")
	_check(recon.zoom == .5 and is_equal_approx(lens.fov, 86.00614), "wide field at initial 0.5x")
	_check(recon.feed._zoom_out.disabled and recon.feed._title.text.contains("×0,5"), "wide zoom readout")
	await _capture("scout_wide")
	var period := TAU * Config.PATROL_RADIUS / Config.PATROL_SPEED
	_check(absf(period - 100.531) < .001 and period < ship.fuel, "one full orbit before refuelling")
	var start_position := ship.position
	var focus := Vector3(POINT.x, AsterTerrain.surface_height(POINT.x, POINT.y), POINT.y)
	for sample in 240:
		recon.tick(period / 240.)
		var basis := lens.global_basis
		_check(basis.is_finite() and basis.y.y > 0. and absf(basis.x.y) < .0001, "level horizon %d" % sample)
		_check((-basis.z).dot(lens.global_position.direction_to(focus)) > .99999, "stationary center %d" % sample)
		_check(absf(Vector2(ship.position.x, ship.position.z).distance_to(POINT) - 96.) < .02, "circle %d" % sample)
		if sample % 60 == 0:
			await _capture("scout_quarter_%d" % (sample / 60))
	_check(ship.phase == Phase.PATROL and ship.position.distance_to(start_position) < .01, "orbit closes after 100.53 s")
	# The second full orbit now needs a second sortie. Follow the real fuel cycle.
	for step in 850:
		recon.tick(.1)
		if ship.phase == Phase.REFUEL:
			break
	_check(ship.phase == Phase.REFUEL and game.map_open(), "fuel exhaustion returns the sensor to the map")
	for step in 350:
		recon.tick(.1)
		if ship.phase == Phase.PATROL:
			break
	_check(ship.phase == Phase.PATROL and ship.destination == POINT and recon.open_scout(), "automatic patrol after refuel")
	recon.pan(Vector2(45., -30.))
	_check(ship.offset.length() > 0. and ship.offset.length() <= Config.PAN_RADIUS + .001, "wide pan")
	for sample in 120:
		recon.tick(period / 120.)
		_check(lens.global_basis.y.y > 0. and absf(lens.global_basis.x.y) < .0001, "panned horizon %d" % sample)
	_check(ship.phase == Phase.PATROL and ship.position.distance_to(start_position) < 1.3, "second complete orbit with pan")
	recon.feed._reset.pressed.emit()
	_check(ship.offset.is_zero_approx(), "restore patrol center")
	var previous := lens.fov
	for i in range(1, Config.ZOOM_STEPS.size()):
		recon.feed._zoom_in.pressed.emit()
		_check(lens.fov < previous and recon.zoom == Config.ZOOM_STEPS[i], "optics step %d" % i)
		if recon.zoom == 1.:
			_check(is_equal_approx(lens.fov, Config.SENSOR_FOV), "original magnification still available")
		previous = lens.fov
	recon.zoom_by(1)
	recon.feed.update_status()
	_check(recon.zoom == 10. and recon.feed._zoom_in.disabled, "telephoto stop")
	for i in Config.ZOOM_STEPS.size():
		recon.zoom_by(-1)
	recon.feed.update_status()
	_check(recon.zoom == .5 and recon.feed._zoom_out.disabled, "back to wide stop")

func _track() -> void:
	var bug: AsterBug = game.assault.spawn_enemy(Vector3(POINT.x, 0, POINT.y))
	bug.set_physics_process(false)
	bug.set_entry_path(PackedVector3Array([Vector3(1, 0, 69), Vector3(5, 0, 55)]))
	bug._organs[0].hp *= .42
	bug.hp *= .87
	await physics_frame
	recon.tick(.12)
	var info = recon.contacts
	_check(not info.frames.has(bug), "night optical range excludes distant orbit center")
	recon.toggle_thermal()
	recon.tick(.12)
	_check(info.frames.has(bug), "IR resolves same night contact")
	recon.toggle_thermal()
	game.daylight.set_clock(150., true)
	recon.tick(.12)
	_check(info.frames.has(bug), "visible contact framed")
	if not info.frames.has(bug):
		return
	info.select(info.frames[bug].get_center())
	_check(info.subject == bug and info.path.size() == 3 and not info.description().contains("Органы целы"), "live health, damage and route")
	await _capture("scout_overview")
	for i in 9:
		recon.zoom_by(1)
	recon.tick(.001)
	var pose: Transform3D = recon.sensor.global_transform
	var magnification: float = recon.zoom
	await _capture("scout_day")
	var visor := pilot.thermal_enabled
	var key := InputEventAction.new()
	key.action = &"thermal"
	key.pressed = true
	root.push_input(key)
	await process_frame
	_check(recon.thermal and info.subject == bug and recon.sensor.global_transform.is_equal_approx(pose)
		and magnification == recon.zoom and pilot.thermal_enabled == visor, "independent thermal hotkey retains framing and selection")
	await _capture("scout_thermal")
	await _measure("thermal", false)
	recon.close()
	_check(game.map_open() and not recon.active and not bug._thermal and info.subject == bug, "back to map with forecast")
	bug._entry_index = 1
	recon.tick(.12)
	_check(info.path.size() == 2, "shorter forecast on new decision")
	game.hud._command_panel.refresh_map()
	await _capture("tracked_route")
	var at: Vector2 = info.last_position
	var obstacle := AsterArt.collider(game, Vector3(10, .4, 10), bug.hit_point().lerp(recon.sensor.global_position, .1), AsterArt.SOLID)
	await physics_frame
	recon.tick(.12)
	bug.position.x += .2
	recon.tick(.12)
	_check(info.subject == null and info.last_position == at and info.path.is_empty(), "occlusion leaves timestamp, no live telemetry")
	obstacle.free()
	_check(recon.open_scout(), "camera reopens")
	await physics_frame
	recon.tick(.12)
	_check(info.subject == null and info.frames.has(bug), "no auto-lock after lost contact")
	if not info.frames.has(bug):
		return
	info.select(info.frames[bug].get_center())
	bug.generation += 1
	recon.tick(.12)
	_check(info.subject == null, "pool reuse cannot hijack a lock")
	info.select(info.frames[bug].get_center())
	bug.damage(99999, Vector3.INF, Vector3.UP, 99999)
	_check(info.subject == null and info.path.is_empty(), "death clears target immediately")
	recon.tick(Config.CONTACT_MEMORY + .1)
	_check(not info.last_position.is_finite(), "last fix expires")

func _flyby() -> void:
	var sound: AsterMachineAudio = game.machine_audio
	var clip := AsterMachineAudio.SCOUT_LOOP
	_check(clip.loop_mode == AudioStreamWAV.LOOP_FORWARD and clip.mix_rate == 48000
		and not clip.stereo and clip.get_length() == 8.0, "approved uncompressed spatial loop")
	var original := ship.position
	var phase := ship.phase
	var ear := sound._listener()
	var key := ship.get_instance_id() * 4
	ship.phase = Phase.TRANSIT
	ship.motion = Vector3.RIGHT * Config.TRAVEL_SPEED
	ship.position = ear + Vector3(-65, 58, 0)
	sound._select_loops()
	sound._physics_process(.25)
	_check(sound._live.has(key), "scout chosen from bounded Machines pool")
	if sound._live.has(key):
		var voice: AudioStreamPlayer3D = sound._live[key].player
		_check(voice.stream == clip and voice.bus == &"Machines" and voice.pitch_scale > 1.0, "approach raises pitch")
		ship.position = ear + Vector3(65, 58, 0)
		sound._physics_process(.38)
		_check(voice.global_position == ship.global_position and voice.pitch_scale < 1.0, "recession lowers pitch, emitter follows aircraft")
		ship.position = ear + Vector3.RIGHT * Config.ENGINE_PROFILE.z
		sound._physics_process(.38)
		_check(not sound._live.has(key), "far cutoff releases scout voice")
		ship.position = ear + Vector3.RIGHT * 18
		ship.phase = Phase.REFUEL
		sound._physics_process(.38)
		_check(not sound._live.has(key) and sound._loops.size() == 8, "service silent, polyphony unchanged")
	ship.position = original
	ship.phase = phase
	ship.motion = Vector3.ZERO

func _weather() -> void:
	game.daylight._storm_left = 100.0
	game.daylight.storm_strength = .35
	ship.sand._rng.seed = 723
	recon.tick(.1)
	_check(recon.active and recon.scouting and ship.phase == Phase.HOME and recon.feed.interference.visible and recon.feed.interference.color.a > 0., "noisy recall before signal loss")
	game.daylight.storm_strength = Config.SIGNAL_LOSS
	recon.tick(.1)
	_check(not recon.active and game.map_open() and ship.phase == Phase.HOME, "storm interrupts feed and recalls patrol")
	game.daylight.storm_strength = .2
	_check(not recon.online(), "fading storm does not restore downlink early")
	game.daylight.storm_strength = 0.
	for i in 90:
		recon.tick(.1)
	_check(ship.phase == Phase.REFUEL, "landed at service")
	_check(recon.assign(Vector2(12, 118)), "new mission during refuel")
	recon.tick(Config.REFUEL_TIME + 1.0)
	recon.tick(.12)
	_check(ship.phase == Phase.BERTH and not recon.open_scout(), "storm holds refuelled aircraft")
	game.daylight._storm_left = 0.0
	for i in 45:
		recon.tick(.1)
	_check(ship.phase == Phase.TRANSIT, "automatic relaunch")
	_check(recon.assign(POINT), "override en route")
	for i in 95:
		recon.tick(.1)
	_check(ship.phase == Phase.PATROL and ship.destination == POINT, "latest assignment wins")
	ship.fuel = .001
	recon.tick(.1)
	_check(ship.phase == Phase.HOME, "automatic fuel reserve recall")
	for i in 300:
		recon.tick(.1)
	_check(ship.destination == POINT and ship.phase in [Phase.TRANSIT, Phase.PATROL], "resume last mission after fuel stop")
