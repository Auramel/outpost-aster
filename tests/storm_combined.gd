extends "res://tests/soldier.gd"

const Match := preload("res://scenes/outpost.tscn")

func _setup() -> void:
	game = Match.instantiate()
	game.balance = game.balance.duplicate()
	game.balance.engineer_initial_count = 1
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	AsterArt.collider(game, Vector3(16., .4, 16.), Vector3(0, 79.8, 0), AsterArt.SOLID)
	player = game.player
	player.respawn(START, true)
	await _frames(12)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--settings-file" in args:
		AsterSettings.config_path = args[args.find("--settings-file") + 1]
	seed(723)
	await _setup()
	game.daylight._storm_duration = 120.
	game.daylight._storm_left = 100.
	game.daylight.storm_strength = 1.
	var crew: AsterEngineering = game.engineering
	var robot := crew.robots[0]
	var field = game.support
	field.tick(.01)
	field.pending[0] = 0
	crew._update_orders()
	_check(robot.mine_slot == 0, "prepaid job in progress")
	robot.sand._rng.seed = 723
	robot.sand.force_landing(robot)
	robot.tick(2.)
	_check(robot.sand.landed and field.pending[0] == 0, "released during storm")
	var gun: AsterTurret = game.turrets[0]
	gun.fault.attempt(1., 1.)
	gun.fault.feed(1., gun.tuning.type)
	_check(crew.work(gun, 10., true) and gun.fault.severity != 0, "manual partial work")
	player.weapons.issue(player.Kind.SNIPER)
	await _tap(&"prone")
	Input.action_press(&"aim")
	# The stance change precedes deployment of the SV-12.
	await _frames(66)
	_check(player.bipod.active and player.bipod._blend == 1., "settled before last round")
	player.effort.spend(100.)
	player.magazine = 1
	player.reserve = 4
	player.fault.rng.seed = 723
	player.fire_rifle()
	_check(player.prone and player.effort.exhausted and player.magazine == 0 and player.reload_left > 0. and player.bipod.active, "storm last shot prone exhausted")
	await _frames(ceili(60. * player.reload_left) + 2)
	_check(player.magazine == 4 and player.reserve == 0 and player.bipod.active, "supported reload")
	for level in [1,2,3]:
		player.fault.severity = level
		player.reload_rifle()
		await _frames(6)
		_check(player.fault.remaining > 0. and player.view.body.jam_progress > 0. and player.bipod.active == (level != 3), "gesture and rest %d" % level)
		if level == 3:
			var left := player.fault.remaining
			game.set_paused(true)
			for i in 6:
				await process_frame
			_check(player.fault.remaining == left and game.paused, "pause preserves remaining work")
			game.set_paused(false)
		await _frames(ceili(60. * player.fault.remaining) + 3)
		_check(not player.fault.severity and player.magazine == 4, "cleared without debit")
	Input.action_release(&"aim")
	await _frames(8)
	_check(crew.work(robot, 100., true), "manual crew recovery")
	crew._update_orders()
	_check(robot.assignment == gun and robot.mine_slot == -1, "urgent service first")
	for i in 3600:
		crew.tick(1. / 60.)
		if robot.sand.down or gun.fault.severity == 0:
			break
	_check(gun.fault.severity == 0 and not gun.fault.marker.visible, "actual repair flight")
	crew._update_orders()
	_check(robot.mine_slot == 0 or robot.servicing, "mine or service after repair")
	player.fault.severity = 2
	player.reload_rifle()
	await _frames(7)
	var mount: Node3D = player.emplacements[0]
	player.global_position = mount.to_global(Vector3(0, .014, 1.65))
	_check(mount.board() and not player.prone and player.fault.remaining == 0. and player.fault.severity == 2, "mount cancels only gesture")
	mount.leave()
	player.reload_rifle()
	await _frames(4)
	player.damage(1.e6, 1.e6)
	_check(not player.alive and player.fault.remaining == 0. and player.mounted == null, "death clears action")
	player.respawn(START, true)
	await _frames(5)
	_check(player.alive and player.input_enabled and not player.prone and player.view.body.jam_progress == 0., "respawn control")
	failures += await preload("res://tests/match_teardown.gd").finish(self,game)
	await _setup()
	_check(not player.fault.severity and not player.prone and not game.paused and not game.engineering.robots[0].sand.down and game.support.pending.is_empty(), "clean next match")
	await _tap(&"prone")
	_check(player.prone, "input after new match")
	failures += await preload("res://tests/match_teardown.gd").finish(self,game)
	print("COMBINED checks=", checks, " failures=", failures)
	quit(int(failures > 0))
