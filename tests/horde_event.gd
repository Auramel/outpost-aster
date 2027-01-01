extends SceneTree

# The director advances at 60 ticks/s. Only the first actor is kept on the board.
# This exercises accounting, not approach speed or battle performance.
const K := AsterBug.Kind
var failed := 0
var checks := 0
var batch: Array[AsterBug] = []
var roster := {}
var survivor: AsterBug

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		printerr("FAIL ", label)

func _track(bug: AsterBug) -> void:
	roster[bug.kind] = roster.get(bug.kind, 0) + 1
	batch.append(bug)

func _run() -> void:
	if "--automated" not in OS.get_cmdline_user_args() or Engine.physics_ticks_per_second != 60:
		quit(2)
		return
	seed(71)
	var dir := ProjectSettings.globalize_path("res://.tools/tmp/swarm6/event")
	DirAccess.make_dir_recursive_absolute(dir)
	AsterSettings.config_path = dir.path_join("test-%d.cfg" % OS.get_process_id())
	var game = preload("res://scenes/outpost.tscn").instantiate()
	game.balance = game.balance.duplicate()
	game.balance.initial_turrets = PackedInt32Array([0,0,0,0,0])
	root.add_child(game)
	current_scene = game
	var a: AsterAssault = game.assault
	a.regular_enabled = false
	var wave := a.horde
	wave.schedule(360., 71)
	game.daylight._storm_wait = 1000.
	game.daylight._storm_left = 0.
	for i in 145:
		await physics_frame
	var clear_wave := preload("res://scripts/horde_ground.gd").new()
	clear_wave.plan_wave(a, 360., 940, 71)
	check(clear_wave._roster.count(K.GROUND) == 658, "clear sky ground share before 60 passengers")
	check(clear_wave._roster.count(K.RAM) == 75, "ram share in clear sky")
	var old := a.spawn_enemy(Vector3(12,1,310), K.SUPER_TANK)
	old.set_physics_process(false)
	var guard := a.spawn_enemy(Vector3(20,1,620), K.REAPER)
	guard.set_physics_process(false)
	var caps := Vector2i(a.ground_cap(), a.flyer_cap())
	game.daylight._storm_left = 500.
	game.daylight._storm_duration = 500.
	a.elapsed = wave._ground_start + .02
	wave.released.connect(_track)
	await physics_frame
	check(wave.active and wave.plan == Vector2i(1500,0), "storm freezes roster")
	check(wave.background == Vector2i(1,0) and wave.guards_at_start == 1, "separate background")
	game.daylight._storm_left = 0.
	game.player.damage(1e6, INF)
	check(not game.player.alive and game.respawn_left > 0., "death")
	game.respawn_left = .05
	for frame in 6:
		await physics_frame
	check(game.player.alive and wave.number == 1 and wave.active, "respawn in same event")
	a.set_physics_process(false)
	var paused_once := false
	for i in 24000:
		a.elapsed += 1./60.
		wave.tick()
		for bug in batch:
			if not survivor:
				survivor = bug
				survivor.set_physics_process(false)
				continue
			bug.awards_kill = false
			a._remove_enemy(bug)
			bug.free()
		batch.clear()
		if wave._sounding and not paused_once:
			paused_once = true
			var current := wave.issued
			var at := a.elapsed
			a.set_physics_process(true)
			game.set_paused(true)
			for frame in 4:
				await process_frame
			check(wave.issued == current and a.elapsed == at, "pause")
			game.set_paused(false)
			a.set_physics_process(false)
			check(game.environment_audio._alert, "siren resumes")
		if wave.finished:
			break
	check(paused_once and wave._warned and not game.environment_audio._alert, "warning and siren end")
	check(wave.finished and not wave.active and wave.number == 1, "one finished event")
	check(wave.issued == Vector2i(1500,0) and wave.living == Vector2i(1,0) and wave.losses.x == 1499, "no replacements")
	check(old in a.enemies and guard in a.enemies and old.horde_number == 0, "old enemies preserved")
	check(not roster.has(K.SUPER_TANK) and not roster.has(K.STARBREAKER) and not roster.has(K.REAPER), "no guardians or crusher")
	check(roster.get(K.GROUND, 0) == 1050, "ground share in storm")
	check(roster.get(K.RAM, 0) == 120, "ram share in storm")
	for kind in game.balance.front_weights:
		check(roster.has(kind), K.keys()[kind])
	check(Vector2i(a.ground_cap(),a.flyer_cap()) == caps, "regular quota restored")
	a.elapsed += game.balance.horde_duration + 1.
	wave.tick()
	check(wave.reinforcement_factor(false) == 1., "reinforcements recover")
	if survivor:
		survivor.damage(1e6, Vector3.INF, Vector3.UP, INF)
		check(wave.living == Vector2i.ZERO and wave.losses == wave.issued, "late death")
	check(a._spawn_wave(false), "ordinary departures resume")
	print("ASTER EVENT checks=", checks, " failures=", failed, " peak batch=", wave.peak_batch, " roster=", roster)
	current_scene = null
	game.free()
	for frame in 10:
		await process_frame
		OS.delay_msec(20)
	quit(int(failed > 0))
