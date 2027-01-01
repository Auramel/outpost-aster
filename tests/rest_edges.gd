extends "res://tests/bipod_motion.gd"

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--automated" in args:
		quit(2)
		return
	if "--settings-file" in args:
		AsterSettings.config_path = args[args.find("--settings-file")+1]
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	player = game.player
	await _frames(8)
	player.weapons.issue(Kind.SNIPER)
	player.clear_aim()
	var at := Vector3(0,40,40)
	AsterArt.collider(game,Vector3(3,.2,2.4),at+Vector3(0,-.1,-.82),AsterArt.SOLID)
	player.global_position = at + Vector3.UP*.02
	player.rotation.y = PI
	player.eye.rotation.x = 0.
	player.velocity = Vector3.ZERO
	player._set_stance(false,true)
	await _frames(25)
	var rest := player.bipod
	Input.action_press(&"aim")
	await _frames(30)
	_check(not rest.active,"air")
	AsterArt.collider(game,Vector3(.16,.18,.5),at+Vector3(.18,-.09,.92),AsterArt.SOLID)
	await _frames(30)
	_check(not rest.active and rest.hint == "Нет второй опоры","one leg")
	var other := AsterArt.collider(game,Vector3(.16,.18,.5),at+Vector3(-.18,-.09,.92),AsterArt.SOLID)
	var stop := AsterArt.collider(game,Vector3(1.,.50,.08),at+Vector3(0,.5,1.35),AsterArt.SOLID)
	await _frames(30)
	_check(not rest.active and rest.hint == "Ствол закрыт","barrel obstructed")
	stop.queue_free()
	await _frames(45)
	_check(rest.active and rest.feet.size() == 2,"paired")
	player.fault.severity = 2
	player.reload_rifle()
	await _frames(6)
	_check(player.fault.remaining > 0. and rest.active,"jam on rest")
	await _frames(160)
	_check(player.fault.severity == 0 and rest.active,"jam cleared")
	other.queue_free()
	await _frames(4)
	_check(not rest.active,"destroyed pad")
	Input.action_release(&"aim")
	await _frames(26)
	player.global_position = Vector3(0,AsterTerrain.surface_height(0,30.)+.04,30.)
	player.velocity = Vector3.ZERO
	await _frames(25)
	Input.action_press(&"aim")
	await _frames(35)
	_check(rest.active,"sand deployment")
	Input.action_press(&"left")
	await _frames(2)
	_check(not rest.active,"release moving")
	Input.action_release(&"aim")
	Input.action_release(&"left")
	await _parapet()
	for kind in [Kind.LMG, Kind.SNIPER]:
		await _service(kind)
	current_scene = null
	game.free()
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	print("ASTER EDGES checks=",checks," failures=",failures)
	quit(int(failures > 0))

func _service(kind: int) -> void:
	var key: String = Catalog.IDS[kind]
	await _prepare(kind, Mode.FIRST)
	Input.action_press(&"aim")
	await _frames(ceili(player.Config.BIPOD_SET*60.)+2)
	var rest := player.bipod
	var pads := rest.feet.duplicate()
	_contact(pads, key)
	player.magazine -= 1
	var reserve := player.reserve
	player.reload_rifle()
	await _frames(23)
	_check(player.reload_left > 0. and rest.active and rest.feet == pads, key + " holds during service")
	await _frames(ceili(player.reload_left * 60.) + 4)
	_check(player.reserve == reserve - 1 and rest.active, key + " reloaded in position")
	for mode in [Mode.FOLLOW, Mode.FIRST, Mode.FOLLOW]:
		player.view.select(mode)
		await _frames(4)
		_check(player.view.third == (mode == Mode.FOLLOW), key + " scoped or follow camera")
		_contact(pads, key + " camera switch")
	_check(rest.active and rest._blend == 1., key + " no fold across F1/F2")
	player.fault.severity = 3
	Input.action_press(&"reload")
	await _frames(2)
	Input.action_release(&"reload")
	await _frames(ceili(player.Config.BIPOD_LIFT*60.)+2)
	_check(player.fault.remaining > 0. and not rest.active and rest._blend == 0., key + " heavy jam releases")
	Input.action_release(&"aim")
	await _frames(174)
	_check(player.fault.severity == 0, key + " heavy jam cleared")
	Input.action_press(&"aim")
	await _frames(ceili(player.Config.BIPOD_SET*60.)+2)
	_check(rest.active and rest.feet.size() == 2, key + " redeploy after heavy jam")
	Input.action_release(&"aim")
	await _frames(25)

func _parapet() -> void:
	player.weapons.issue(Kind.LMG)
	player.clear_aim()
	player._set_stance(false)
	player.global_position = Vector3(31.3,16.207,7.059)
	player.rotation.y = PI
	player.eye.rotation.x = -.06
	player.velocity = Vector3.ZERO
	player.view.select(Mode.FIRST)
	await _frames(70)
	var rest := player.bipod
	Input.action_press(&"aim")
	await _frames(30)
	_check(not rest.active and player.aim_amount == 1., "low parapet standing leaves ADS free")
	Input.action_release(&"aim")
	Input.action_press(&"crouch")
	await _frames(28)
	var target := player.eye.global_position - player.eye.global_basis.z * 50.
	var panel := AsterArt.collider(game,Vector3(8.,8.,.1),target + Vector3.BACK * .05,AsterArt.SOLID)
	await _frames(2)
	rest.release(true)
	Input.action_press(&"aim")
	await _frames(30)
	var free := await _burst(target, false)
	Input.action_release(&"aim")
	await _frames(50)
	Input.action_press(&"aim")
	await _frames(ceili(player.Config.BIPOD_SET*60.)+2)
	var supported := await _burst(target, true)
	_check(supported < free * .5, "lower climb from same firing point")
	panel.queue_free()
	await _frames(16)
	var pads := rest.feet.duplicate()
	print("FlightDeckRim ",player.global_position," pads=",pads," active=",rest.active)
	_contact(pads, "flight deck parapet")
	for pad in pads:
		_check(absf(pad.y - 16.813) < .01, "physical parapet cap")
	Input.action_release(&"aim")
	await _frames(15)
	player.look(Vector2(210., -24.))
	await _frames(3)
	_contact(pads, "sector off sights")
	for mode in [Mode.FREE, Mode.FOLLOW, Mode.FIRST]:
		player.view.select(mode)
		await _frames(4)
		_check(player.view.mode == mode, "survey camera")
		_contact(pads, "off sights camera %d" % mode)
	for held in [false, true]:
		if held:
			Input.action_press(&"aim")
			await _frames(14)
		for empty in [false, true]:
			if empty:
				player.magazine = 1
			var count := player.magazine
			var reserve := player.reserve
			player.fire_rifle()
			if not empty:
				player.reload_rifle()
			_check(player.reload_left > 0., "started reload %s %s" % [held, empty])
			for frame in ceili(player.reload_left * 60.) + 4:
				if frame == 34:
					player.view.select(Mode.FOLLOW)
				if frame == 162:
					player.view.select(Mode.FIRST)
				await physics_frame
				_contact(pads, "parapet service %s %s %d" % [held, empty, frame])
				if not rest.active:
					break
			if not rest.active:
				player._advance_reload(player.reload_left)
				break
			_check(player.magazine == player.magazine_capacity() and player.reserve == reserve - (player.magazine_capacity() - count + 1), "one transfer")
		if not rest.active:
			break
	Input.action_press(&"left")
	await _frames(1)
	_check(not rest.active and player.velocity.x > 0., "step immediately lifts")
	Input.action_release(&"left")
	await _frames(36)
	_check(not rest.active and rest._blend == 0., "held aim cannot recapture")
	Input.action_release(&"aim")
	Input.action_release(&"crouch")
	await _frames(34)
	player.rotation.y = PI
	player.eye.rotation.x = 0.
	var ledge := AsterArt.collider(game,Vector3(1.,.22,.3),Vector3(player.global_position.x,17.21,8.011),AsterArt.SOLID)
	await _frames(3)
	Input.action_press(&"aim")
	await _frames(ceili(player.Config.BIPOD_SET*60.)+2)
	_contact(rest.feet.duplicate(), "raised parapet standing")
	player.set_tool(2)
	await _frames(2)
	_check(not rest.active and rest._blend == 0., "tool change releases")
	Input.action_release(&"aim")
	player.weapons.issue(Kind.RIFLE)
	for crouched in [false, true]:
		if crouched:
			Input.action_press(&"crouch")
		await _frames(30)
		Input.action_press(&"aim")
		await _frames(55)
		game.hud._update()
		_check(player.aim_amount == 1. and not rest.active and rest.feet.is_empty() and not rest.root.visible, "A-02 free at ledge %s" % crouched)
		_check(rest.hint.is_empty() and not game.hud._rest.visible, "no A-02 prompt at ledge %s" % crouched)
		Input.action_release(&"aim")
	Input.action_release(&"crouch")
	ledge.queue_free()
	player.weapons.issue(Kind.LMG)
	player._set_stance(false,true)
	await _frames(54)

func _burst(target: Vector3, supported: bool) -> float:
	_check(player.bipod.active == supported and player.aim_amount == 1., "burst stance")
	# The stock moves the eye to the rigid pivot. Compare recoil relative
	# to the sight line after seating instead of the previous eye height.
	var axis := -player.eye.global_basis.z
	_check(absf(axis.y-sin(-.06)) < .001,"same pitch without compensation")
	target = player.eye.global_position + axis*((target.z-player.eye.global_position.z)/axis.z)
	seed(723)
	var count := player.magazine
	var height := 0.
	var drop := 0.
	var rounds := 0
	var ticks := PackedInt32Array()
	Input.action_press(&"fire")
	for tick in 25:
		await physics_frame
		if count - player.magazine == rounds:
			continue
		var shot: AsterBallistics.Round = game.ballistics._rounds.back()
		var t := (target.z - shot.launch.z) / shot.initial_velocity.z
		height += shot.point_at(t).y - target.y
		drop += .5 * AsterBallistics.GRAVITY * t * t
		ticks.append(tick)
		rounds += 1
	Input.action_release(&"fire")
	_check(rounds == 8 and count - player.magazine == 8, "eight rounds in 25 ticks")
	var rise := (height + drop) / 8.
	print("M75 supported=",player.bipod.active," ticks=",ticks," mean height at 50 m=",height / 8.," corrected rise=",rise)
	return absf(rise)
