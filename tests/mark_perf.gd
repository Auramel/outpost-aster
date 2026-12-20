extends SceneTree

# Use tests/swarm_perf.py release_run with --automated --case tour|stock|full.
# Optional --capture-dir DIR saves reference frames outside measurement windows.
const Match := preload("res://scenes/outpost.tscn")
const SIZE := Vector2i(3440, 1440)
const SEED := 723
const MIB := 1048576.
const STEP := 12
const GROUP_SIZES := [9, 5, 7]
const CARD_FRAMES := 6
var game: Node
var player: AsterPlayer
var args := OS.get_cmdline_user_args()
var captures := ""
var failed := false
var focus_losses := 0


func _initialize() -> void:
	root.focus_exited.connect(func(): focus_losses += 1)
	_run.call_deferred()
	_watchdog.call_deferred()


func _watchdog() -> void:
	var deadline := Time.get_ticks_msec() + 120000
	while Time.get_ticks_msec() < deadline:
		await process_frame
	printerr("FAIL mark probe timeout")
	quit(2)


func _check(ok: bool, what: String) -> void:
	if not ok:
		failed = true
		printerr("FAIL ", what)


func _frames(count: int) -> void:
	for i in count:
		await RenderingServer.frame_post_draw


func _picture(label: String) -> void:
	if captures.is_empty():
		return
	var image := root.get_texture().get_image()
	_check(image.save_png(captures.path_join(label + ".png")) == OK, "capture " + label)
	await _frames(8)


func _run() -> void:
	if "--automated" not in args or "--case" not in args or DisplayServer.get_name() == "headless" \
			or "--fixed-fps" in OS.get_cmdline_args():
		quit(2)
		return
	var scenario: String = args[args.find("--case") + 1]
	if "--capture-dir" in args:
		captures = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(captures)
	await AsterDisplay.apply(root, AsterDisplay.Mode.FULLSCREEN, SIZE)
	root.content_scale_size = SIZE
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	Engine.max_fps = 0
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-mark-%d.cfg" % OS.get_process_id())
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	AsterSettings.graphics_overrides = AsterGraphics.valid_overrides({&"scale": 100})
	seed(SEED)
	game = Match.instantiate()
	game.balance = game.balance.duplicate()
	game.balance.first_storm_delay = Vector2(10000., 10000.)
	root.add_child(game)
	current_scene = game
	player = game.player
	for action in [&"forward", &"left", &"back", &"right", &"crouch", &"jump", &"sprint", &"fire", &"aim"]:
		InputMap.action_erase_events(action)
	game.set_process_unhandled_input(false)
	game.assault.horde.schedule(INF, SEED)
	seed(SEED)
	game.assault._rng.seed = SEED
	game.assault._flyer_rng.seed = SEED + 1
	game.assault._special_rng.seed = SEED + 2
	var first: Vector2 = game.balance.super_tank_first
	game.assault._next_super_tank = game.assault._special_rng.randf_range(first.x, first.y)
	game.daylight._weather_rng.seed = SEED + 3
	game.dust._rng.seed = SEED + 4
	game.bug_movement_audio._rng.seed = SEED + 5
	game.machine_audio._rng.seed = SEED + 6
	game.daylight.set_clock(72. if scenario == "tour" else -75., true)
	player.global_position = Vector3(-14.59697, 2.4, 17.30684)
	player.rotation.y = PI + .028
	player.eye.rotation.x = .015
	if scenario == "tour":
		game.assault.set_physics_process(false)
	elif scenario == "full":
		game.set_test_base()
	else:
		_check(scenario == "stock", "valid scenario")
	paused = true
	if not root.has_focus():
		root.grab_focus()
	await _frames(30)
	var buffers: Dictionary = game.daylight.render_sample.last
	print("MARK SETUP ", JSON.stringify({"scenario":scenario, "sizes":buffers, "screen":root.size,
		"quality":AsterSettings.graphics_quality, "scale":root.scaling_3d_scale, "seed":SEED,
		"vsync":DisplayServer.window_get_vsync_mode(), "hz":Engine.physics_ticks_per_second,
		"os":OS.get_name(), "renderer":RenderingServer.get_current_rendering_method(),
		"driver":RenderingServer.get_current_rendering_driver_name(), "gpu":RenderingServer.get_video_adapter_name(),
		"audio":AudioServer.call("get_driver_name") if AudioServer.has_method("get_driver_name") else "",
		"mounts":game.turrets.size(), "t5":game.dreadnoughts.size(), "drones":game.ammo_fleet.drones.size(),
		"engineers":game.engineering.robots.size(), "caps":[game.assault.ground_cap(), game.assault.flyer_cap()]}))
	_check(Vector2i(root.get_texture().get_size()) == SIZE and root.size == SIZE
		and root.scaling_3d_scale == 1. and str(buffers.get("internal")) == str(SIZE), "native")
	_check(Engine.physics_ticks_per_second == 60 and DisplayServer.window_get_vsync_mode() == 0, "timing")
	_check(game.turrets.size() == (22 if scenario == "full" else 7), "garrison")
	_check(game.dreadnoughts.size() == (2 if scenario == "full" else 0), "battery")
	paused = false
	if scenario == "tour":
		await _tour()
	else:
		await _battle(scenario)
	current_scene = null
	game.queue_free()
	for i in 8:
		await process_frame
		OS.delay_msec(15)
	print("MARK DONE ", scenario, " ok=", not failed)
	quit(int(failed))


func _shots() -> int:
	var total := 0
	for gun in game.turrets + game.dreadnoughts:
		total += gun.shots_fired
	return total


func _usage() -> Dictionary:
	return {
		"renderer":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / MIB,
		"buffers":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED) / MIB,
		"resources":Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT),
		"nodes":Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		"at":Time.get_ticks_msec()}


# Include action costs in the first interval. All clocks are wall time.
func _window(label: String, frames: int, step := Callable()) -> void:
	focus_losses = 0
	var focused := root.has_focus()
	var times := PackedFloat64Array()
	var draws := PackedInt32Array()
	var peak := 0
	var shots := _shots()
	var first_tick: float = game.assault.elapsed
	var last := Time.get_ticks_usec()
	var start := last
	while times.size() < frames or (frames == 0 and game.assault.elapsed < 116. and not game.lost):
		if step.is_valid():
			step.call(times.size())
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		times.append((now - last) * .001)
		last = now
		draws.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		peak = maxi(peak, game.assault.enemies.size())
	var elapsed: float = game.assault.elapsed - first_tick
	_check(focused and root.has_focus() and focus_losses == 0, label + " focus")
	_check(not game.lost and player.alive and game.daylight.storm_strength <= .001, label + " active, clear")
	if frames == 0:
		_check(peak > 0 and _shots() > shots and absf(elapsed - (last - start) * .000001) < .20, label + " live combat")
	print("MARK SAMPLE ", JSON.stringify({"name":label, "ms":times, "draws":draws, "active":peak,
		"shots":_shots() - shots, "counts":_usage(), "from":first_tick, "to":game.assault.elapsed,
		"focused":focused and focus_losses == 0, "camera":root.get_camera_3d().global_position}))
	await _frames(3)


func _battle(scenario: String) -> void:
	# Same skip as siege_timing.gd. Advance only between warm-up and the measured fight.
	while game.assault.elapsed < 8.:
		await RenderingServer.frame_post_draw
	var limit := Engine.max_physics_steps_per_frame
	RenderingServer.render_loop_enabled = false
	Engine.max_physics_steps_per_frame = limit * STEP
	Engine.physics_ticks_per_second = 60 * STEP
	Engine.time_scale = STEP
	while game.assault.elapsed < 96. and not game.lost:
		await process_frame
	Engine.time_scale = 1.
	Engine.physics_ticks_per_second = 60
	Engine.max_physics_steps_per_frame = limit
	RenderingServer.render_loop_enabled = true
	if not root.has_focus():
		root.grab_focus()
	while game.assault.elapsed < 100. and not game.lost:
		await RenderingServer.frame_post_draw
	await _window(scenario, 0)
	await _picture(scenario)


func _move(where: Vector3, yaw: float, pitch: float) -> void:
	player.global_position = where
	player.rotation.y = yaw
	player.eye.rotation.x = pitch
	player.velocity = Vector3.ZERO


func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _tour() -> void:
	game.set_test_funds()
	_move(Vector3(2.44, 7.116, -9.573), PI / 2., -.098)
	await _frames(60)
	await _window("rack", 120)
	await _picture("rack")
	for id in [1, 2, 3, 4, 0]:
		game.set_tuning(true, AsterTuningPanel.Page.RACK)
		await _frames(12)
		if id == 1:
			await _picture("issue")
		await _window("issue%d" % id, 24, func(n: int):
			if n == 0:
				_check(game.purchase_weapon(id), "issue %d" % id))
	_move(Vector3(31.3, 16.207, 5.96), PI, -.105)
	await _frames(24)
	await _window("cameras", 216, func(n: int):
		var key: Key = [KEY_F2, KEY_F3, KEY_F1][floori(n / 24.) % 3]
		if n % 24 in [0, 5]:
			_key(key, n % 24 == 0)
		if n % 24 == 23:
			var mode := (floori(n / 24.) + 1) % 3
			_check(player.view.mode == mode and player.view.third == (mode > 0), "camera %d" % mode))
	var gun := player.emplacements[0]
	await _window("hmg", 120, func(n: int):
		if n < 60:
			var distance := lerpf(3., 1.65, n / 59.)
			_move(gun.to_global(Vector3(0, .014, distance)), PI, -.18)
		if n == 65:
			_check(gun.board(), "HMG"))
	await _picture("hmg")
	gun.leave()
	for z in [33, 40, 47]:
		print("MARK FIELD ", z)
		game.support.mines_left = 0.
		game.tuning_open = true
		game.terminal_page = AsterTuningPanel.Page.MAP
		_check(game.support.order_mines(Vector2(0, z)), "field %d" % z)
	game.set_tuning(false)
	_check(game.support.mine_count() == 30, "30 charges")
	_move(Vector3(0, AsterTerrain.surface_height(0, 29.) + .06, 29.), PI, -.115)
	await _frames(36)
	await _window("fields", 180)
	await _picture("fields")
	game.set_paused(true)
	await _frames(18)
	var warm_counts := {}
	for visit in 6:
		await _window("open%d" % visit, 12, func(n: int):
			if n == 0:
				game.hud._codex_button.pressed.emit())
		var book = game.hud._codex
		if not book:
			_check(false, "codex")
			return
		var cards := []
		for group in GROUP_SIZES.size():
			for entry in GROUP_SIZES[group]:
				cards.append(Vector2i(group + 1, entry))
		await _window("browse%d" % visit, cards.size() * CARD_FRAMES, func(n: int):
			if n % CARD_FRAMES != 0:
				return
			var card: Vector2i = cards[floori(n / float(CARD_FRAMES))]
			if card.y == 0:
				book.select_group(card.x)
			else:
				book.select_entry(card.y)
			_check(book._group == card.x and book._index == card.y, "visit card %s" % card))
		if visit == 0:
			book.select_group(1)
			book.select_entry(0)
			_check(book._entry.key == &"rifle", "assault rifle on turntable")
			await _frames(12)
			await _picture("rifle")
			var yaw: float = book._viewer._orbit.x
			book._spin.button_pressed = true
			await _window("spin", 180)
			_check(book._viewer._orbit.x != yaw, "spinning")
			book._spin.button_pressed = false
			book.select_group(2)
			book.select_entry(2)
			_check(book._entry.key == &"dragonfly", "stationary specimen")
			await _frames(12)
			await _picture("dragonfly")
			await _window("still", 120)
			_check(not book._viewer.is_processing()
				and book._viewer._view.render_target_update_mode in [SubViewport.UPDATE_DISABLED, SubViewport.UPDATE_ONCE],
				"idle viewport")
		await _window("close%d" % visit, 24, func(n: int):
			if n == 0:
				game.hud._codex.close())
		_check(game.hud._codex == null, "codex closed")
		book = null
		await _frames(12)
		var counts := _usage()
		print("MARK CLOSED ", JSON.stringify(counts))
		if visit == 1:
			warm_counts = counts
		elif visit > 1:
			_check(counts.nodes == warm_counts.nodes and counts.resources == warm_counts.resources,
				"live nodes and resources after close")
	game.set_paused(false)
