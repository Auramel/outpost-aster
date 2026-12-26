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
	current_scene = null
	game.free()
	await create_timer(.4).timeout
	print("ASTER EDGES checks=",checks," failures=",failures)
	quit(int(failures > 0))
