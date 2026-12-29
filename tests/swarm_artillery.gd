extends SceneTree

const DT := 1. / 60.
var trial := preload("res://scripts/swarm_battle.gd").new()
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", label)

func _run() -> void:
	seed(71)
	var game: Node = load("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.process_mode = Node.PROCESS_MODE_DISABLED
	var site: AsterTurretSite = game.get_node("DREADNOUGHT_01")
	site.begin()
	site.repair(game.balance.construction_work[site.type])
	for i in 4:
		await physics_frame
	trial.full_native = true
	game.assault.battle_trial = trial
	_exercise(game, site.dreadnought)
	game.assault.battle_trial = null
	trial.free()
	failures += await preload("res://tests/match_teardown.gd").finish(self, game)
	print("SWARM ARTILLERY failures=", failures)
	quit(int(failures > 0))

func _exercise(game: Node, gun: AsterDreadnought) -> void:
	var battery: AsterDreadnoughtBattery = game.barrage
	var pool := trial.pool
	var sand: AsterRedCanyon.SandStep = game.get_meta(AsterRedCanyon.SAND_STEP)
	var spacing := Vector3(AsterAssault.CELL_SIZE, AsterAssault.SPACING, AsterAssault.TANK_SPACING)
	var starts := PackedVector3Array([Vector3(-12, 0, 72), Vector3(-10, 0, 72), Vector3(-8, 0, 72)])
	var goals := PackedVector3Array([Vector3(-12, 0, 40), Vector3(-10, 0, 40), Vector3(-8, 0, 40)])
	if not pool.setup(sand.faces, starts, goals, PackedFloat32Array([.3, .5, .7]), game.balance.ground_speed, spacing) \
			or not pool.battle(game.get_world_3d(), sand._clearance, PackedFloat32Array([1., 1., 1.]),
				AsterRedCanyon.CAVE_THROAT_DEPTH, AsterBalance.MARCH_COMBAT_RADIUS):
		_check(false, "native setup")
		return
	_check(pool.artillery(71., 72.)[0].size() == 3 and pool.artillery(72., 73.)[0].is_empty(), "sector endpoints")
	trial.routes.setup(game, pool, PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]))
	trial.routes.advance(DT)
	pool.reindex()
	battery._assign([])
	var led := false
	for i in 3:
		var aim := pool.track(pool.handle(i))
		if aim[1].length_squared() > 0. and gun.aim_point.is_equal_approx(gun.predict(aim[0], aim[1])):
			led = true
	_check(led and game.assault.enemies.is_empty(), "moving native group with tube lead")
	for i in 300:
		if gun.aligned():
			break
		gun.tick(DT, 0.)
	_check(gun.ready_to_fire() and gun.aligned(), "ready to fire")
	battery._replan = AsterDreadnoughtBattery.TARGET_REFRESH
	_check(pool.orbital(pool.positions()[1], .2, 1.).size() == 1, "one death")
	battery.tick(DT, [])
	_check(gun.shots_fired == 0 and not gun.aim_point.is_finite(), "no shot at remaining pair between scans")
