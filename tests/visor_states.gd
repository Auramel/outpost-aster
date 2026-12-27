extends "res://tests/bipod_motion.gd"

func _glove_contact() -> void:
	var stroke := preload("res://scripts/visor_stroke.gd").new()
	var load_now := Vector3(.42, .24, .33)
	stroke.advance(0., .95, load_now)
	var pads := stroke.image.get_pixel(28, 2)
	var grip := stroke.image.get_pixel(28, 3)
	var far := stroke.image.get_pixel(109, 2)
	_check(pads.r < pads.g and pads.g < pads.b and pads.b < pads.a and pads.a < 0., "separate pad tracks")
	_check(pads != far and grip.r > stroke.image.get_pixel(0, 3).r, "hand rolls and presses into arc")
	stroke.reset()
	stroke.advance(0., .13, load_now)
	stroke.advance(.13, .39, load_now)
	stroke.advance(.39, .95, load_now)
	_check(pads == stroke.image.get_pixel(28, 2) and grip == stroke.image.get_pixel(28, 3), "print independent of frame duration")
	stroke.finish(load_now)
	stroke.advance(0., .5, load_now)
	_check(pads != stroke.image.get_pixel(28, 2) and grip != stroke.image.get_pixel(28, 3), "new contact pattern")
	_check(far == stroke.image.get_pixel(109, 2), "interruption preserves earlier print beyond glove")
	stroke.reset()
	stroke.advance(0., 1., Vector3.ZERO)
	_check(stroke.image.get_pixel(28, 3) == Color.TRANSPARENT, "no fresh print on clean glass")

func _state(label: String, expected: StringName) -> void:
	var hud: AsterHUD = game.hud
	hud._update()
	await _frames(2)
	_check(hud._figure.pose == expected, label+" actual "+str(hud._figure.pose))
	_check(hud._stamina.visible and hud._figure.spent == player.effort.exhausted, label+" energy")
	_check(hud._health.text == str(ceili(player.hp)) and hud._health_bar.max_value == player.max_hp, label+" health")
	_check(hud._respawns.text.contains("×%d" % game.points), label+" lives")
	var a := hud._figure.get_global_rect()
	var b := hud._respawns.get_global_rect()
	_check(a.position.x >= 0. and a.end.y <= b.position.y and b.end.y <= hud.size.y, label+" bounds")
	_capture(label,false)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--automated" in args:
		quit(2)
		return
	_glove_contact()
	if "--settings-file" in args:
		AsterSettings.config_path = args[args.find("--settings-file")+1]
	if "--capture-dir" in args and DisplayServer.get_name() != "headless":
		output = args[args.find("--capture-dir")+1]
		DirAccess.make_dir_recursive_absolute(output)
		root.content_scale_size = Vector2i(3440,1440) if "--wide" in args else Vector2i(1920,1080)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
		RenderingServer.render_loop_enabled = false
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	game.daylight.set_clock(72.,true)
	player = game.player
	player.global_position = Vector3(0, AsterTerrain.surface_height(0,26.)+.06,26.)
	player.rotation.y = PI
	await _frames(20)
	await _state("idle",&"idle")
	Input.action_press(&"forward")
	await _frames(15)
	await _state("walk",&"walk")
	Input.action_press(&"sprint")
	await _frames(17)
	await _state("sprint",&"sprint")
	player.effort.spend(100.)
	await _frames(3)
	await _state("spent",&"walk")
	Input.action_release(&"sprint")
	Input.action_release(&"forward")
	await _frames(24)
	player.effort.reset()
	var wall := AsterArt.collider(game,Vector3(3,3,.2),player.global_position+Vector3(0,1,1.),AsterArt.SOLID)
	Input.action_press(&"forward")
	Input.action_press(&"sprint")
	await _frames(36)
	await _state("blocked",&"idle")
	Input.action_release(&"forward")
	Input.action_release(&"sprint")
	wall.queue_free()
	Input.action_press(&"crouch")
	await _frames(26)
	_check(is_equal_approx(player.eye.position.y, player.CROUCH_EYE), "eyes reach crouch height")
	await _state("crouch",&"crouch")
	Input.action_release(&"crouch")
	await _frames(33)
	_check(is_equal_approx(player.eye.position.y, player.STAND_EYE), "finish standing before dropping prone")
	player._set_stance(false,true)
	await _frames(56)
	_check(is_equal_approx(player.eye.position.y, player.PRONE_EYE), "eyes reach prone height")
	await _state("prone",&"prone")
	Input.action_press(&"forward")
	await _frames(16)
	await _state("crawl",&"crawl")
	Input.action_release(&"forward")
	player._set_stance(false)
	player.damage(35.)
	game.daylight.set_clock(425.,true)
	await _frames(70)
	_check(is_equal_approx(player.eye.position.y, player.STAND_EYE) and player.view.body.prone_amount == 0., "full rise from prone")
	_check(player.max_hp == 100. and player.hp == 71., "fixed armour reduces a 35 point hit by six")
	await _state("night",&"idle")
	game.daylight._storm_duration = 100.
	game.daylight._storm_left = 60.
	game.daylight.storm_strength = 1.
	game.daylight.set_clock(425.,true)
	await _frames(12)
	await _state("sand",&"idle")
	var station: Node3D = game.terminals[AsterTuningPanel.Page.ARMORY]
	var at := station.global_position
	at.y = AsterCommandLift.FLOOR_Y + .08
	player.global_position = at + station.global_basis.z * 1.85
	await _frames(8)
	game.set_tuning(true)
	_check(game.tuning_open,"reach armory")
	await _state("terminal",&"idle")
	game.set_tuning(false)
	var post := player.emplacements[2]
	player.global_position = post.to_global(Vector3(0,0,1.65))
	await _frames(12)
	_check(post.board(),"board")
	await _state("mounted",&"idle")
	post.leave()
	player.view.set_remote(true)
	await _state("remote",&"idle")
	player.view.set_remote(false)
	player.damage(99999.)
	await _state("dead",&"idle")
	player.respawn(Vector3(0, AsterTerrain.surface_height(0,26.)+.06,26.))
	await _frames(12)
	await _state("respawn",&"idle")
	current_scene = null
	game.free()
	# Fixed-step headless simulation can outrun the audio driver on teardown.
	for i in 8:
		await process_frame
		OS.delay_msec(20)
	print("ASTER VISOR checks=",checks," failures=",failures)
	quit(int(failures > 0))
