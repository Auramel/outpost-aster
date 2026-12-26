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
	for kind in [Kind.RIFLE, Kind.LMG, Kind.SNIPER]:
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
	await _frames(32)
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
		_check(player.view.third == (mode == Mode.FOLLOW and kind != Kind.SNIPER), key + " scoped or follow camera")
		_contact(pads, key + " camera switch")
	_check(rest.active and rest._blend == 1., key + " no fold across F1/F2")
	player.fault.severity = 3
	Input.action_press(&"reload")
	await _frames(2)
	Input.action_release(&"reload")
	await _frames(25)
	_check(player.fault.remaining > 0. and not rest.active and rest._blend == 0., key + " heavy jam releases")
	Input.action_release(&"aim")
	await _frames(174)
	_check(player.fault.severity == 0, key + " heavy jam cleared")
	Input.action_press(&"aim")
	await _frames(32)
	_check(rest.active and rest.feet.size() == 2, key + " redeploy after heavy jam")
	Input.action_release(&"aim")
	await _frames(25)
