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
	await _capture("day")
	hud.report_kill(0,0,AsterBug.Kind.SHOOTER,game.support)
	hud.report_kill(0,0,AsterBug.Kind.FLYER,game.turrets[0])
	hud.report_kill(0,0,AsterBug.Kind.REAPER,null)
	hud.report_kill(0,0,AsterBug.Kind.STORMCALLER,game.turrets[0])
	hud.report_kill(42,0,AsterBug.Kind.GROUND,player)
	await _capture("feed")
	hud._update_feed(AsterHUD.NOTICE_TIME)
	game.daylight.set_clock(370., true)
	await _capture("night")
	await _exercise()
	current_scene = null
	game.free()
	for i in 5:
		await process_frame
		OS.delay_msec(20)
	print("VISOR failures=", failed)
	quit(int(failed > 0))

func _exercise() -> void:
	_check(hud._weapon.text == "А-02 КРЕЧЕТ" and hud._pouches.text == "Ф-3 ×1   ·   ИГ-8 ×1", "names and counts without binding hints")
	_check(hud._score.text == AsterUI.count(12780), "single BO balance")
	var wide := root.content_scale_size.y == 1440
	_check(hud._score.get_theme_font_size(&"font_size") == (37 if wide else 28) and hud._rifle.get_theme_font_size(&"font_size") == (48 if wide else 36), "numerals follow viewport height")
	_check(hud._health.get_theme_font_size(&"font_size") >= 20 and hud._visor.is_visible_in_tree(), "health inside visor")
	await _key(KEY_F4)
	_check(hud._fps.visible, "F4 displays FPS")
	await _key(KEY_F4)
	_check(not hud._fps.visible, "F4 closes FPS")
	game.daylight.set_clock(75., true)
	await _key(KEY_F2)
	await _capture("follow")
	_check(player.view.third and not player.view.inspecting and not hud._visor.visible, "F2 follows the operator")
	await _key(KEY_F3)
	player.look(Vector2(2.42, -.14) / player.sensitivity)
	await _capture("orbit")
	_check(player.view.orbiting and not hud._fps.visible and hud._context.text.is_empty(), "F3 orbits without FPS or prompts")
	await _key(KEY_F1)
	_check(player.eye.current and not player.view.requested and hud._visor.visible, "F1 returns to the visor")
	await _key(KEY_G)
	_check(player.tool == 1 and player.weapons.throw_left == 0., "G leaves grenade inventory untouched")
	await _key(KEY_4)
	await _capture("frag")
	_check(hud._weapon.text == "Ф-3 ×1" and hud._pouches.text == "ИГ-8 ×1", "current and next grenade")
	await _key(KEY_4)
	await _capture("pulse")
	_check("ИГ-8" in hud._weapon.text and "Ф-3" in hud._pouches.text and player.weapons.grenades == [1,1], "other grenade ready without spending")
	await _armour()
	player.set_tool(1)
	player.hp = 22.
	player.magazine = 3
	player.reload_rifle()
	player.reload_left *= .65
	game.daylight._storm_duration = 100.
	game.daylight._storm_left = 60.
	game.daylight.storm_strength = 1.
	await physics_frame
	await physics_frame
	await _capture("low")
	_check(hud._health.text == "22" and hud._health_fill.bg_color == AsterHUD.DANGER, "low health")
	_check(hud._reload_bar.is_visible_in_tree() and hud._reload_bar.ratio > 0. and hud._reload_bar.ratio < 1., "partial reload progress")
	_check(hud._weather.visible and "ПЕРЕЗАРЯДКА" in hud._weapon.text, "weather and reload together")

func _armour() -> void:
	await _key(KEY_F3)
	player.look(Vector2(-2.39, -.13) / player.sensitivity)
	player.view.tick(.1)
	_check(player.max_hp == 100. and player.view.body.model.find_child("Helmet", true, false).is_visible_in_tree(), "standard helmet and health")
	await _capture("operator")
	var camera := Camera3D.new()
	game.add_child(camera)
	camera.cull_mask = player.view.chase.cull_mask
	camera.fov = 39.
	for angle: int in [-1, 1]:
		camera.global_position = player.to_global(Vector3(.48, 1.48, angle * 1.17))
		camera.look_at(player.to_global(Vector3(0, 1.24, 0)))
		camera.make_current()
		await _capture("back" if angle == 1 else "cuirass")
	player.view.chase.make_current()
	camera.queue_free()
	await _key(KEY_F2)
	await _key(KEY_F1)
	_check(hud._visor.visible, "standard helmet in first person")

func _check(ok: bool, label: String) -> void:
	if not ok:
		failed += 1
		printerr("FAIL ", label)

func _key(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		for i in 3:
			await physics_frame

func _capture(label: String) -> void:
	hud._update()
	for i in 8:
		await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var box := hud._ammo_panel
	var score := hud._score.get_parent() as Control
	print("HUD ", label, " ", image.get_size(), " ", hud.size, " ammo=", box.get_global_rect(), " score=", score.get_global_rect())
	_check(hud.get_global_rect().encloses(hud._vitals_panel.get_global_rect()) and hud.get_global_rect().encloses(box.get_global_rect()) and hud.get_global_rect().encloses(score.get_global_rect()), "in bounds " + label)
	if image.get_size() != root.content_scale_size or image.save_jpg(folder.path_join(label + ".jpg"), .94) != OK:
		failed += 1
