extends SceneTree

const Fault := preload("res://scripts/sand_fault.gd")
const Catalog := preload("res://scripts/weapon_tuning.gd")
var failures := 0
var checks := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		printerr("FAIL fault ", label)
		failures += 1

func _run() -> void:
	var game = load("res://scenes/outpost.tscn").instantiate()
	game.balance = game.balance.duplicate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	var player: AsterPlayer = game.player
	player.set_physics_process(false)
	await physics_frame
	await physics_frame
	var clock := Fault.new()
	clock.rng.seed = 723
	_check(clock.attempt(0., 1.) and not clock.attempt(1., 1.), "clear, then failed feed")
	for level in [1,2,3]:
		for fps in [30,60,120]:
			clock.severity = level
			clock.begin()
			var duration := clock.duration
			var ticks := 0
			while clock.severity and ticks < 5 * fps:
				clock.advance(1. / fps)
				ticks += 1
			_check(absf(float(ticks)/fps - duration) < 1.01/fps, "time independent")
	for id in 5:
		player.weapons.issue(id)
		for level in [1,2,3]:
			player.magazine = 1
			player.reserve = 2
			player._shot_timer = 0.
			player.fault.severity = level
			var shots: int = game.ballistics._rounds.size()
			var audio: int = player.weapon_audio.shot_stats[Catalog.IDS[id]].events
			player.fire_rifle()
			_check(shots == game.ballistics._rounds.size() and player.magazine == 1 and player.reload_left == 0., "no phantom shot")
			_check(audio == player.weapon_audio.shot_stats[Catalog.IDS[id]].events, "no report")
			player.reload_rifle()
			var left := player.fault.remaining
			player.reload_rifle()
			_check(left > 0. and left == player.fault.remaining, "R starts once")
			player.set_tool(2)
			player.set_tool(1)
			_check(player.fault.severity == level and player.fault.remaining == 0., "interrupt")
			player.reload_rifle()
			player._physics_process(.18)
			_check(player.view.body.jam_progress > 0., "gesture")
			player.fault.advance(left)
			player.view.body.jam_progress = 0.
			player.fire_rifle()
			_check(player.magazine == 0 and player.reserve == 2 and player.reload_left > 0., "resume and auto reload")
			player._advance_reload(player.reload_left)
			var loaded := mini(2, player.magazine_capacity())
			_check(player.magazine == loaded and player.reserve == 2 - loaded, "one debit " + str(Catalog.IDS[id]))
	var gun: Node3D = player.emplacements[0]
	player.global_position = gun.to_global(Vector3(0, .014, 1.65))
	_check(gun.board(), "seat")
	for level in [1,2,3]:
		gun.fault.severity = level
		var stock := Vector2i(gun.rounds, gun.reserve)
		_check(not gun.trigger(true) and Vector2i(gun.rounds, gun.reserve) == stock, "station silent")
		gun.load_from_stock()
		gun._physics_process(.27)
		_check(gun.fault.progress() > 0. and player.view.body.jam_progress > 0., "station gesture")
		gun._physics_process(5.)
		_check(gun.fault.severity == 0 and Vector2i(gun.rounds, gun.reserve) == stock, "station service")
	gun.leave()
	var families := {}
	for site: AsterTurretSite in game.turret_sites:
		if families.has(site.type):
			continue
		var t: Node3D = site.dreadnought if is_instance_valid(site.dreadnought) else site.turret
		if not is_instance_valid(t):
			continue
		families[site.type] = true
		var ammo: int = t.rounds
		_check(not t.fault.attempt(1., 1.), "jam")
		t.fault.feed(0., site.type)
		_check(not t.ready_to_fire() and t.fault.marker.visible, "full hp, no recovery")
		var job: Node3D = site if t is AsterDreadnought else t
		_check(game.engineering.needs_work(job), "job")
		_check(game.engineering.work(job, Fault.SERVICE*.5, true) and t.fault.severity != 0, "manual start")
		_check(game.engineering.work(job, Fault.SERVICE*.5, false) and t.fault.severity == 0, "KSM completes")
		_check(not game.engineering.work(job, 1., true) and not t.fault.marker.visible and t.rounds == ammo, "one finish")
		if t is AsterDreadnought:
			# The initial T-5 never went through the assembly phase.
			_check(not site.building and not is_instance_valid(site._assembly), "preinstalled T-5")
			var robot: AsterEngineer = game.engineering.robots[0]
			robot.set_task(site, false, PackedVector3Array())
			robot.global_position = site.attack_position() + Vector3.UP * .45
			_check(not t.fault.attempt(1., 1.), "second jam")
			robot.tick(1. / 60.)
			_check(robot.working and t.fault.severity != 0, "KSM services installed T-5")
			for i in 300:
				if not t.fault.severity:
					break
				robot.tick(1. / 60.)
			_check(robot.working and t.fault.severity == 0 and t.rounds == ammo, "KSM completes T-5 service")
	_check(families.size() == 5, "all families")
	print("FAULT checks=", checks, " failures=", failures)
	current_scene = null
	game.queue_free()
	for i in 6:
		await process_frame
		OS.delay_msec(20)
	quit(int(failures > 0))
