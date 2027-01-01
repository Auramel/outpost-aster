extends SceneTree

var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)

func _run() -> void:
	seed(723)
	var game = load("res://scenes/outpost.tscn").instantiate()
	game.balance = game.balance.duplicate()
	game.balance.engineer_initial_count = 2
	game.balance.drone_initial_count = 1
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	game.player.set_physics_process(false)
	await physics_frame
	await physics_frame
	var crew: AsterEngineering = game.engineering
	var robot := crew.robots[0]
	var other := crew.robots[1]
	var drone: AsterAmmoDrone = game.ammo_fleet.drones[0]
	var scout = game.recon.flight
	var field = game.support
	field.tick(.01)
	field.pending[0] = 0
	crew._update_orders()
	_check(robot.mine_slot == 0, "paid assignment claimed")
	for unit in [robot, other, drone, scout]:
		unit.sand._rng.seed = 723
		unit.global_position += Vector3.UP * 3.
	for unit in crew.robots:
		unit.sand.force_landing(unit)
	_check(field.pending[0] == 0 and robot.mine_slot == -1, "interrupted mine claim released")
	for i in 180:
		crew.tick(.016)
	_check(robot.sand.landed and other.sand.landed and field.pending[0] == 0, "all crew down")
	_check(crew.work(robot, 100., true) and not robot.mining_suspended, "manual rescue")
	for i in 1800:
		crew.tick(.016)
		if not other.sand.down:
			break
	_check(not other.sand.down, "second engineer rescued in flight by free engineer")
	crew._update_orders()
	_check(field.pending.get(0, -1) != 0, "interrupted order resumed")
	var mount: Node3D = game.turrets[0]
	var kind: int = mount.tuning.type
	var original: int = game.warehouse.stock(kind)
	for lose in [false, true]:
		drone.dispatch(mount)
		drone._kind = kind
		drone.payload = game.warehouse.take(kind, 3)
		drone.sand.force_landing(drone)
		drone.tick(10.)
		_check(drone.payload == 3 and not mount.delivery_drone and game.warehouse.stock(kind) == original - 3, "reserved cargo isolated")
		if lose:
			drone.damage(1.e6, 1.e6)
			_check(not drone.payload and game.warehouse.stock(kind) == original - 3, "lost cargo never refunded")
		else:
			_check(crew.work(drone, 100., true) and drone.payload == 3, "repaired courier retains cargo")
			for i in 1500:
				drone.tick(.05)
				if drone.flight == AsterAmmoDrone.Flight.PARKED:
					break
			_check(game.warehouse.stock(kind) == original and drone.payload == 0, "exact return at dock")
	scout.buy()
	scout.assign(Vector2(0,76))
	scout.sand.force_landing(scout)
	scout.tick(30., true)
	_check(not game.recon.online() and scout.sand.landed, "scout offline")
	_check(crew.work(scout, 100., true) and not scout.sand.down, "scout recovered")
	game.daylight.storm_strength = 1.
	var wind := AsterBattleDust.STORM_WIND.normalized()
	robot.sand.update(robot, game, .01, true)
	_check(robot.sand.speed(wind, 12.) < 12. and robot.sand.speed(-wind, 12.) < robot.sand.speed(wind, 12.), "wind compensation")
	failures += await preload("res://tests/match_teardown.gd").finish(self, game)
	print("DRONE checks=", checks, " failures=", failures)
	quit(int(failures > 0))
