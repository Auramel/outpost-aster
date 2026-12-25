extends SceneTree

var game: Node
var hud: AsterHUD
var player: AsterPlayer
var folder: String
var failed := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--automated" not in args or "--capture-dir" not in args or DisplayServer.get_name() == "headless":
		quit(2)
		return
	folder = args[args.find("--capture-dir") + 1]
	DirAccess.make_dir_recursive_absolute(folder)
	AsterSettings.config_path = folder.path_join("visor.cfg")
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	root.content_scale_size = Vector2i(3440,1440) if "--wide" in args else Vector2i(1920,1080)
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	game = load("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	player = game.player
	hud = game.hud
	game.daylight.set_clock(75., true)
	game.combat_points = 12780
	player.global_position = Vector3(31.3, 16.207, 5.96)
	player.rotation.y = PI
	player.eye.rotation.x = -.105
	for i in 12:
		await physics_frame
	var cycle: AsterDaylight = game.daylight
	if "--reel" in args:
		for frame in 360:
			cycle.set_clock(frame * (600.0 / 360.0), true)
			game.dust.storm(1.0 / 24.0, player.eye)
			await RenderingServer.frame_post_draw
			var shot := root.get_texture().get_image()
			if shot.save_jpg(folder.path_join("%04d.jpg" % frame), .93) != OK:
				failed += 1
		quit(int(failed > 0))
		return
	for stamp in [0, 24, 75, 150, 276, 300, 324, 384, 599]:
		cycle.set_clock(float(stamp), true)
		game.dust.storm(.25, player.eye)
		await _capture("%03d" % stamp)
	cycle.set_clock(150.0, true)
	player.weather.deposits = Vector3(.9,.84,.59)
	player.weather.condensation = .8
	await _capture("dirty")
	player.view.body.wipe_progress = .54
	player.weather.wipe_lens(.54)
	await _capture("wipe")
	var inside: float = player.weather.condensation
	player.view.body.wipe_progress = 0.
	player.weather.wipe_lens(1.0)
	_check(inside > 0.0 and player.weather.condensation == inside and player.weather.residual.length() > 0.0 and player.weather.deposits == Vector3.ZERO, "inner moisture and edge residual")
	await _capture("after")
	player.weather.reset_lens()
	player.rotation.y = PI * .5
	cycle._storm_wait = 5.0
	game.dust.storm(.1, player.eye)
	await _capture("front")
	cycle._storm_wait = 0.
	for frame in 96:
		cycle.advance(.125)
		game.dust.storm(.125, player.eye)
		game.exposure.tick(game, .125)
		await physics_frame
	_check(cycle.storm_active() and cycle.storm_strength > .99, "active storm")
	await _capture("squall")
	for stamp in range(1201):
		cycle.set_clock(float(stamp), true)
		_check(cycle.special_waves_available() == (stamp % 600 >= 150), "wave schedule")
		_check(cycle.phase_remaining() > 0 and cycle.phase_remaining() <= cycle.phase_length(), "phase timer")
		_check(cycle.sunlight * cycle.moonlight == 0., "single key light")
		_check(cycle._sun.basis.is_finite(), "finite light basis")
	current_scene = null
	game.free()
	for i in 5:
		await process_frame
		OS.delay_msec(20)
	print("VISOR failures=", failed)
	quit(int(failed > 0))

func _check(ok: bool, label: String) -> void:
	if not ok:
		failed += 1
		printerr("FAIL ", label)

func _capture(label: String) -> void:
	hud._update()
	for i in 8:
		await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var box := hud._rifle.get_parent() as Control
	var score := hud._score.get_parent() as Control
	print("HUD ", label, " ", image.get_size(), " ", hud.size, " ammo=", box.get_global_rect(), " score=", score.get_global_rect())
	_check(hud.get_global_rect().encloses(box.get_global_rect()) and hud.get_global_rect().encloses(score.get_global_rect()), "in bounds " + label)
	if image.get_size() != root.content_scale_size or image.save_jpg(folder.path_join(label + ".jpg"), .94) != OK:
		failed += 1
