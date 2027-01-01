extends Node

const FRONTAGE := preload("res://scripts/swarm_frontage.gd")

# Stage 1 only. Both flags run the same strip of the real canyon. No
# regular waves, attacks, telemetry in the match, or writes to user settings.
const SIZE := Vector2i(3440, 1440)
const STEPS := 960
const WARM := 60
const FRONT := 159.
const VIEW := preload("res://scripts/swarm_march_view.gd")
const NEW := "--swarm-march"
const OLD := "--hq14-march"

class EndMarker extends Node:
	var trial: Node

	func _physics_process(_delta: float) -> void:
		trial.finish_tick()

	func _process(_delta: float) -> void:
		trial.finish_view()

var args := OS.get_cmdline_user_args()
var count := preload("res://scripts/swarm_air.gd").trial_size(args, 1000)
var native := NEW in args
var trial_key := 71
var close := "--march-close" in args
var headless := DisplayServer.get_name() == "headless"
var game: Node
var assault: AsterAssault
var camera := Camera3D.new()
var view: VIEW
var march: AsterSwarmMarch
var starts := PackedVector3Array()
var frames := PackedInt64Array()
var gpu := PackedFloat64Array()
var steps := 0
var warm := 0
var measuring := false
var active := false
var begin := 0
var last_frame := 0
var tick_us := 0
var view_us := 0
var start_us := 0
var snapshots := []
var focus_losses := 0

func _ready() -> void:
	process_priority = 80
	process_physics_priority = 80
	_setup.call_deferred()

func _setup() -> void:
	if native == (OLD in args) or Engine.physics_ticks_per_second != 60 or Engine.time_scale != 1.:
		_fail("choose one mode at 60 Hz")
		return
	var root := get_window()
	Engine.max_fps = 0
	var low := OS.get_processor_name().contains("Apple M1") or "--march-low" in args
	AsterSettings.graphics_quality = AsterGraphics.Quality.LOW if low else AsterGraphics.Quality.HIGH
	AsterSettings.graphics_overrides.clear()
	if not headless:
		await AsterDisplay.apply(root, AsterDisplay.Mode.FULLSCREEN, SIZE)
		root.content_scale_size = SIZE
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
		root.focus_exited.connect(func():
			if measuring:
				focus_losses += 1)
	var key_arg := args.find("--key")
	if key_arg >= 0 and key_arg + 1 < args.size():
		trial_key = int(args[key_arg + 1])
	seed(trial_key)
	AsterEffects.prepare_fire()
	game = load("res://scenes/outpost.tscn").instantiate()
	game.balance = game.balance.duplicate()
	game.balance.initial_turrets = PackedInt32Array([0, 0, 0, 0, 0])
	game.balance.engineer_initial_count = 0
	add_child(game)
	game.set_physics_process(false)
	game.player.set_physics_process(false)
	# The listener stays at the base, outside footstep range in both runs.
	game.bug_movement_audio.set_physics_process(false)
	game.hud.set_process(false)
	game.hud.set_physics_process(false)
	game.hud.hide()
	game.daylight.set_clock(116.)
	game.environment_audio._rng.seed = trial_key
	game.environment_audio._gust_wait = 30.
	assault = game.assault
	assault.set_physics_process(not native)
	assault.regular_enabled = false
	assault._cave_cursor = AsterRedCanyon.ground_size()
	assault.horde.schedule(INF, trial_key)
	camera.fov = game.player.eye.fov
	camera.far = game.player.eye.far
	add_child(camera)
	camera.make_current()
	_camera()
	if not headless:
		Engine.max_physics_steps_per_frame = clampi(STEPS - steps if measuring else WARM - warm, 1, 8)
	if not _populate():
		_fail("failed to prepare march")
		return
	# Only the probe and HQ-14 actors occupy priorities 80..82. The
	# two brackets exclude scenery, capture, frame wait and statistics.
	var end := EndMarker.new()
	end.trial = self
	end.process_priority = 82
	end.process_physics_priority = 82
	add_child(end)
	if not headless:
		RenderingServer.frame_post_draw.connect(_frame)
	active = true
	print("MARCH READY ", "swarm" if native else "hq14", " ", OS.get_processor_name())

func _populate() -> bool:
	var targets := PackedVector3Array()
	var phases := PackedFloat32Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = trial_key
	for i in count:
		var jitter := rng.randf_range(-1., 1.)
		var z := FRONT + (i / FRONTAGE.FILES) * 1.66 + rng.randf_range(-.38, .38)
		var x := FRONTAGE.lane(i, z, jitter)
		starts.append(Vector3(x, AsterTerrain.surface_height(x, z) + .025, z))
		targets.append(Vector3(FRONTAGE.approach(x, z, 85.), 0, 85.))
		phases.append(fmod((i % 37) * .27, 1.))
	if native:
		march = AsterSwarmMarch.new()
		var sand: AsterRedCanyon.SandStep = game.get_meta(AsterRedCanyon.SAND_STEP)
		var spacing := Vector3(AsterAssault.CELL_SIZE, AsterAssault.SPACING, AsterAssault.TANK_SPACING)
		if not march.setup(sand.faces, starts, targets, phases, game.balance.ground_speed, spacing):
			return false
		view = VIEW.new()
		add_child(view)
		view.setup(game, count)
		view.update_instances(march.instances())
		return true
	assault.horde.active = true
	assault.horde.ground_cap = count
	assault.process_physics_priority = 81
	for i in count:
		var bug := assault.spawn_enemy(starts[i])
		if not bug:
			return false
		bug.set_entry_path(PackedVector3Array([targets[i]]))
		bug._phase = float(i % 37)
		bug._stride_phase = phases[i]
		bug.process_physics_priority = 81
		bug.process_priority = 81
	return true

func _camera() -> void:
	var z: float = FRONT - (warm + steps) * game.balance.ground_speed / 60.
	var offset := 4. if close else 27.
	camera.position = Vector3(9, AsterTerrain.surface_height(9, z) + (2.1 if close else 26.), z - offset)
	camera.rotation = Vector3(-.25 if close else -.48, PI, 0)

func _physics_process(delta: float) -> void:
	if not active:
		return
	start_us = Time.get_ticks_usec()
	if native and not march.advance(delta):
		_fail("march left open sand at step %d" % (steps + warm))

func finish_tick() -> void:
	if not active:
		return
	if measuring:
		tick_us += Time.get_ticks_usec() - start_us
		steps += 1
		if steps % 240 == 0:
			_sample()
	else:
		warm += 1
	if headless and ((not measuring and warm == WARM) or steps == STEPS):
		_frame()

func _process(_delta: float) -> void:
	if not active:
		return
	_camera()
	if not headless:
		Engine.max_physics_steps_per_frame = clampi(STEPS - steps if measuring else WARM - warm, 1, 8)
	start_us = Time.get_ticks_usec()
	if native and not headless:
		view.update_instances(march.instances())

func finish_view() -> void:
	if active and measuring:
		view_us += Time.get_ticks_usec() - start_us

func _sample() -> void:
	var points := PackedVector3Array()
	if native:
		points = march.positions()
	else:
		for bug in assault.enemies:
			points.append(bug.global_position)
	var progress := 0.
	var slowest := INF
	var cells := {}
	var crossed := 0
	for i in points.size():
		var length := starts[i].z - points[i].z
		progress += length
		slowest = minf(slowest, length)
		crossed += int(points[i].z <= 150.)
		var key := Vector2i(floori(points[i].x / 8.), floori(points[i].z / 8.))
		cells[key] = cells.get(key, 0) + 1
	snapshots.append({"step":steps, "count":points.size(), "mean_m":progress / count,
		"first":str(points[0]), "min_m":slowest, "z150":crossed, "peak_8m":cells.values().max()})

func _frame() -> void:
	if not active:
		return
	var now := Time.get_ticks_usec()
	if not measuring:
		if warm < WARM:
			return
		if "--march-shot" in args and not headless and OS.has_environment("ASTER_MARCH_DIR"):
			var path := OS.get_environment("ASTER_MARCH_DIR").path_join("march-%s-%s.png" % ["new" if native else "old", "close" if close else "wide"])
			print("MARCH SHOT ", path, " ", get_window().get_texture().get_image().save_png(path))
		_sample()
		print("MARCH BEGIN")
		if "--march-trace" in args and OS.has_environment("ASTER_MARCH_DIR"):
			var marker := FileAccess.open(OS.get_environment("ASTER_MARCH_DIR").path_join("begin"), FileAccess.WRITE)
			if marker:
				marker.close()
		begin = Time.get_ticks_usec()
		last_frame = begin
		measuring = true
		Engine.max_physics_steps_per_frame = 8
		return
	if not headless:
		frames.append(now - last_frame)
		last_frame = now
		var ms := RenderingServer.viewport_get_measured_render_time_gpu(get_window().get_viewport_rid())
		if ms > 0.:
			gpu.append(ms)
	if steps < STEPS:
		return
	active = false
	var wall := (now - begin) * .000001
	var result := {"key":trial_key, "mode":"new" if native else "old", "cpu":OS.get_processor_name(), "headless":headless,
		"release":OS.has_feature("release"), "speed":game.balance.ground_speed, "bodies":assault.enemies.size(),
		"warm":warm, "steps":steps, "samples":snapshots, "frames":frames.size(), "seconds":wall,
		"fps":frames.size() / wall, "tick_ms":tick_us * .001 / steps, "view_ms_per_tick":view_us * .001 / steps,
		"cpu_ms":(tick_us + view_us) * .001 / steps, "gpu_ms":null, "focus_losses":focus_losses,
		"low":AsterSettings.graphics_quality == AsterGraphics.Quality.LOW, "close":close}
	if not headless:
		var total := 0.
		for duration in gpu:
			total += duration
		if not gpu.is_empty():
			result.gpu_ms = total / gpu.size()
		result.size = str(get_window().get_texture().get_size())
		result.scale = get_window().scaling_3d_scale
		result.window = get_window().mode
		result.vsync = DisplayServer.window_get_vsync_mode()
		result.driver = RenderingServer.get_current_rendering_driver_name()
		result.display = game.daylight.render_sample.last if game.daylight.render_sample else {}
		frames.sort()
		result.p99_ms = frames[ceili(frames.size() * .99) - 1] * .001
		result.p95_ms = frames[floori(frames.size() * .95)] * .001
		var worst := ceili(frames.size() * .01)
		var total_us := 0
		for i in worst:
			total_us += frames[-1 - i]
		result.low_fps = 1e6 * worst / total_us
	print("MARCH RESULT ", JSON.stringify(result))
	_shutdown.call_deferred()

func _shutdown() -> void:
	game._stop_audio()
	game.queue_free()
	# Fixed-tick runs can end before the mixer retires its last voices.
	for i in 10:
		await get_tree().process_frame
		OS.delay_msec(20)
	get_tree().quit()

func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_pressed() and event.keycode == KEY_ESCAPE:
		get_tree().quit()

func _fail(reason: String) -> void:
	active = false
	printerr("MARCH FAILED ", reason)
	get_tree().quit(1)
