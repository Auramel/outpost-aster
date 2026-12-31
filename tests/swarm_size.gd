extends SceneTree

const K := AsterBug.Kind
const Air := preload("res://scripts/horde_air.gd")
const Ground := preload("res://scripts/horde_ground.gd")
var checks := 0
var failed := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		printerr("FAIL ", label)

func _run() -> void:
	if not "--automated" in OS.get_cmdline_user_args():
		quit(2)
		return
	var dir := ProjectSettings.globalize_path("res://.tools/tmp/swarm7/ui/size")
	DirAccess.make_dir_recursive_absolute(dir)
	AsterSettings.config_path = dir.path_join("test-%d.cfg" % OS.get_process_id())
	var cfg := ConfigFile.new()
	cfg.set_value("unrelated", "value", 71)
	cfg.save(AsterSettings.config_path)
	AsterSettings.load_from_disk()
	_check(AsterSettings.horde_size == 1500, "legacy settings")
	for pair in [[-1,10], [1514,1510], [2999,3000], [5000,3000], ["3000",1500]]:
		cfg.set_value("game", "horde_size", pair[0])
		cfg.save(AsterSettings.config_path)
		AsterSettings.load_from_disk()
		_check(AsterSettings.horde_size == pair[1], "saved range and type")
	var gui := DisplayServer.get_name() != "headless"
	var size := Vector2i(1920,1080) if "--hd" in OS.get_cmdline_user_args() else Vector2i(3440,1440)
	if gui:
		await create_timer(.65).timeout
		await AsterDisplay.apply(root, AsterDisplay.Mode.WINDOWED if size.x == 1920 else AsterDisplay.Mode.BORDERLESS, size)
		await create_timer(.35).timeout
	var game: Node = preload("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	var a: AsterAssault = game.assault
	a.regular_enabled = false
	var wave := a.horde
	wave.schedule(360., 71)
	for step in 145:
		await physics_frame
	game.set_paused(true)
	game.hud._options.pressed.emit()
	var panel: AsterSettingsPanel = game.hud._settings
	panel.select_tab(2)
	var slider := panel.horde_size
	_check(slider.value == 1500. and slider.min_value == 10. and slider.max_value == 3000. and slider.step == 10., "slider bounds")
	slider.value = 10.
	_check(AsterSettings.horde_size == 10, "minimum size")
	slider.value = 3000.
	for frame in 5:
		await process_frame
	if gui:
		_check(root.size == size and slider.is_visible_in_tree() and panel._pages[2].get_global_rect().encloses(slider.get_global_rect()), "settings fit")
		root.get_texture().get_image().save_png(dir.path_join("general-%d.png" % size.x))
	panel.close()
	AsterSettings.horde_size = 1500
	AsterSettings.load_from_disk()
	cfg.load(AsterSettings.config_path)
	_check(AsterSettings.horde_size == 3000 and cfg.get_value("unrelated", "value") == 71, "save and restore")
	game.set_paused(false)
	a.set_physics_process(false)
	game.daylight._storm_left = 0.
	game.daylight._storm_wait = 10000.
	a.elapsed = wave._ground_start + .02
	wave.tick()
	_check(wave.plan == Vector2i(2000,1000) and wave._front.orders.size() == 1880 and wave._air.passengers == 120, "maximum mixed roster")
	var kinds := PackedInt32Array()
	var last := 0.
	for flight in wave._air.starts:
		kinds.append(flight.kind)
		last = maxf(last, flight.eta)
	_check(kinds.size() == 1000 and kinds.count(K.FLYER) == 520 and kinds.count(K.KAMIKAZE) == 300 and kinds.count(K.TRANSPORTER) == 120 and kinds.count(K.THUNDERWING) == 60, "maximum flyer shares")
	_check(is_equal_approx(wave.last_eta, a.elapsed + last), "forecast through final arrival")
	game.hud._update_render_stats()
	_check(AsterUI.count(3000) in game.hud._fps.text and "План 2000 / 1000" in game.hud._fps.text, "maximum F4 plan")
	game.daylight._storm_wait = last / 2.
	wave._freeze(a.elapsed)
	_check(wave.plan == Vector2i(3000,0) and wave._front.orders.size() == 3000, "maximum forecast storm")
	game.daylight._storm_left = 5.
	wave._freeze(a.elapsed)
	_check(wave.plan == Vector2i(3000,0) and wave._front.orders.size() == 3000, "maximum current storm")
	game.daylight._storm_left = 0.
	game.daylight._storm_wait = 10000.
	AsterSettings.horde_size = 730
	wave._freeze(a.elapsed)
	wave.tick()
	_check(wave.plan == Vector2i(487,243) and wave._front.orders.size() == 487 - wave._air.passengers, "selected size and no extra passengers")
	var horizon: float = wave.last_eta - a.elapsed
	AsterSettings.horde_size = 380
	wave.tick()
	_check(wave.plan == Vector2i(487,243), "frozen wave")
	game.hud._update_render_stats()
	var lines: String = game.hud._fps.text
	_check("380" in lines and "План 487 / 243" in lines, "F4 distinct current and upcoming")
	game.daylight._storm_wait = horizon / 2.
	wave._freeze(a.elapsed)
	_check(wave.plan == Vector2i(380,0) and wave._front.orders.size() == 380, "forecast")
	game.daylight._storm_wait = 10000.
	wave._freeze(a.elapsed)
	_check(wave.plan == Vector2i(253,127) and wave._air.starts.size() == 127, "clear again")
	_check(game.balance.horde_limit == 1500, "legacy event selector unchanged")
	var rng := RandomNumberGenerator.new()
	rng.seed = 83
	for count in range(10, 3001, 10):
		var air := roundi(count / 3.)
		var seats := 0
		for i in air:
			seats += int(Air._kind(i, air) == K.TRANSPORTER)
		_check(absf(seats - .12 * air) < 1., "passenger share")
		for active in [true, false]:
			var n := count - (air + seats if active else 0)
			var ground := Ground.roster(game.balance, n, rng)
			_check(ground.size() == n and not (K.REAPER in ground or K.STARBREAKER in ground or K.SUPER_TANK in ground), "exact ground roster")
			for kind in game.balance.front_weights:
				_check(ground.count(kind) == roundi(n * game.balance.front_weights[kind]), "ground share")
	failed += await preload("res://tests/match_teardown.gd").finish(self,game)
	print("ASTER SIZE checks=",checks," failures=",failed)
	quit(int(failed > 0))
