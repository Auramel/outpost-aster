extends "res://tests/bipod_motion.gd"
# Isolated live-camera gallery. --fixed-fps 60 -- --automated --settings-file ... --capture-dir ... [--wide | --reel]

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not ("--automated" in args and "--capture-dir" in args and "--settings-file" in args) or DisplayServer.get_name() == "headless":
		quit(2)
		return
	AsterSettings.config_path = args[args.find("--settings-file")+1]
	output = args[args.find("--capture-dir")+1]
	DirAccess.make_dir_recursive_absolute(output)
	root.content_scale_size = Vector2i(3440,1440) if "--wide" in args else Vector2i(1920,1080)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	RenderingServer.render_loop_enabled = false
	seed(727)
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	game.daylight.set_clock(72., true)
	player = game.player
	await _frames(8)
	if "--reel" in args:
		await _exchange(Kind.SHOTGUN)
		await _exchange(Kind.LAUNCHER)
		await _legs()
	else:
		for id in [Kind.RIFLE, Kind.LMG, Kind.SHOTGUN, Kind.SNIPER, Kind.LAUNCHER]:
			await _field(id)
	current_scene = null
	game.free()
	for i in 6:
		await process_frame
		OS.delay_msec(15)
	print("ASTER FIELD checks=%d failures=%d" % [checks, failures])
	quit(int(failures > 0))

func _ready_at(id: int, mode: int, place: Vector3) -> void:
	player.weapons.issue(id)
	player.clear_aim()
	player.global_position = place + Vector3.UP * .014
	player._set_stance(false, false)
	player.velocity = Vector3.ZERO
	player.rotation.y = PI
	player.eye.rotation.x = -.06
	player.view.select(mode)
	player._shot_timer = 0.
	await _frames(26)

func _field(id: int) -> void:
	var key: String = Catalog.IDS[id]
	game.daylight.set_clock(72., true)
	await _ready_at(id, Mode.FIRST, TERRACE)
	_capture(key + "-F1", false)
	Input.action_press(&"left")
	await _frames(11)
	_capture(key + "-move", false)
	Input.action_release(&"left")
	await _frames(12)
	Input.action_press(&"aim")
	await _frames(24)
	_capture(key + "-aim", false)
	Input.action_release(&"aim")
	await _frames(16)
	player.view.select(Mode.FOLLOW)
	await _frames(18)
	_check(player.view.third, key + " F2")
	_capture(key + "-F2", false)
	var original := root.get_camera_3d()
	var side := Camera3D.new()
	game.add_child(side)
	side.cull_mask = player.view.chase.cull_mask
	side.fov = 43.
	side.global_position = player.to_global(Vector3(-1.48, 1.65, -1.02))
	side.look_at(player.to_global(Vector3(0, 1.39, -.36)))
	side.make_current()
	side.force_update_transform()
	game.hud.hide()
	_capture(key + "-side", false)
	game.hud.show()
	original.make_current()
	side.free()
	player.view.select(Mode.FIRST)
	player.fault.severity = 2
	player.reload_rifle()
	await _frames(36)
	_check(player.fault.remaining > 0., key + " clearing")
	_capture(key + "-jam", false)
	await _frames(73)
	_check(player.fault.severity == 0, key + " cleared")
	player.weapons.enhance(id)
	player.magazine -= 1
	player.reload_rifle()
	await _frames(ceili(player._reload_duration * Engine.physics_ticks_per_second * .32))
	_capture(key + "-reload", false)
	await _frames(ceili(player.reload_left * Engine.physics_ticks_per_second) + 8)
	_check(player.magazine == player.magazine_capacity(), key + " seated")
	player._set_stance(false, true)
	await _frames(23)
	_capture(key + "-prone", false)
	game.daylight.set_clock(390., true)
	await _frames(18)
	_capture(key + "-night", false)
	game.daylight.set_clock(72., true)
	await _ready_at(id, Mode.FIRST, Vector3(.73, 7.116, -9.573))
	player.rotation.y = PI / 2.
	await _frames(18)
	_capture(key + "-wall", false)
	var muzzle := player._weapon_slot.to_global(player._primary_tip())
	_check(player._weapon_retract == 0. and player._weapon_slot.is_visible_in_tree()
		and AsterArt.ray(player.get_world_3d(),player.eye.global_position,muzzle,player.WEAPON_COVER).is_empty(),
		key + " visible muzzle clear of wall")
	print("FIELD ", key, " clearance=", player._fire_depth)

func _frame(key: String, index: int) -> void:
	var folder := output.path_join(key)
	if index == 0:
		DirAccess.make_dir_recursive_absolute(folder)
	RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	_check(image.get_size() == root.content_scale_size and image.save_jpg(folder.path_join("%04d.jpg" % index), .95) == OK, key)

func _exchange(id: int) -> void:
	await _ready_at(id, Mode.FIRST, TERRACE)
	var shot := 6
	var start := 13 if id == Kind.SHOTGUN else shot
	# Capture every other physics tick, including the return to ready.
	var count := start + ceili(Catalog.RELOAD[id] * Engine.physics_ticks_per_second / 2.) + 10
	for i in count:
		if i == shot:
			player.fire_rifle()
		if i == start and id == Kind.SHOTGUN:
			player.reload_rifle()
		await _frames(2)
		_frame(Catalog.IDS[id], i)
	_check(player.magazine == player.magazine_capacity() and player.reserve == player.reserve_capacity() - 1, "recorded transfer")

func _legs() -> void:
	await _prepare(Kind.LMG, Mode.FOLLOW)
	var side := Camera3D.new()
	game.add_child(side)
	side.cull_mask = player.view.chase.cull_mask
	side.fov = 43.
	side.global_position = player.to_global(Vector3(-1.21, .71, -1.35))
	side.look_at(player.to_global(Vector3(0, .34, -.45)))
	game.hud.hide()
	for i in 82:
		if i == 8:
			Input.action_press(&"aim")
		if i == 34:
			_check(player.bipod.active and player.bipod.feet.size() == 2, "recorded contacts")
			player.fire_rifle()
		if i == 54:
			Input.action_release(&"aim")
		if i == 63:
			_check(player.bipod.active, "survey on rest")
			Input.action_press(&"left")
		await _frames(2)
		side.make_current()
		_frame("bipod", i)
	Input.action_release(&"left")
	_check(not player.bipod.active and player.bipod._blend == 0., "recorded fold")
	side.free()
