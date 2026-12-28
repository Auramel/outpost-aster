extends SceneTree

# --headless --fixed-fps 60 --script tests/armor_targets.gd -- --automated
const GAME := preload("res://scenes/outpost.tscn")
const Kind = AsterBug.Kind
const Type = AsterTurretTuning.Type
var game: Node
var director: AsterAssault
var battery: AsterDreadnoughtBattery
var stinger: AsterTurret
var gun: AsterDreadnought
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(value: bool, label: String) -> void:
	if value:
		print("PASS ", label)
	else:
		failures += 1
		printerr("FAIL ", label)

func _fresh() -> void:
	if is_instance_valid(game):
		game.free()
	game = GAME.instantiate()
	game.balance = game.balance.duplicate()
	game.balance.first_storm_delay = Vector2(10000, 10000)
	game.balance.initial_turrets = PackedInt32Array([1, 1, 1, 2])
	game.balance.engineer_initial_count = 0
	root.add_child(game)
	current_scene = game
	director = game.assault
	director.set_physics_process(false)
	game.ammo_fleet.process_mode = Node.PROCESS_MODE_DISABLED
	stinger = game.get_node("STINGER_01").turret
	for turret: AsterTurret in game.turrets:
		turret.rounds = 0
	battery = game.barrage
	var site: AsterTurretSite = game.get_node("DREADNOUGHT_01")
	site.begin()
	site.repair(game.balance.construction_work[Type.DREADNOUGHT])
	gun = site.dreadnought
	for tick in 5:
		await physics_frame

func _fixed(kind: AsterBug.Kind, x: float, z: float, height := 0.06) -> AsterBug:
	var enemy := director.spawn_enemy(Vector3(x, AsterTerrain.surface_height(x, z) + height, z), kind)
	enemy.set_physics_process(false)
	return enemy

func _priorities() -> void:
	game.set_physics_process(false)
	var tuning := stinger.tuning
	var penetration := [48.0, 51.2, 56.0, 62.4, 70.4, 80.0]
	var damage := [83., 86.6, 92., 99.2, 108.2, 119.]
	for rank in penetration.size():
		if rank > 0:
			tuning.apply_upgrade(AsterTurretTuning.StingerPath.PENETRATION)
		_check(is_equal_approx(tuning.penetration(), penetration[rank]),
			"Stinger penetration rank %d: expected %s, got %s" % [rank, penetration[rank], tuning.penetration()])
		_check(is_equal_approx(tuning.damage(), damage[rank]),
			"Stinger damage rank %d: expected %s, got %s" % [rank, damage[rank], tuning.damage()])
	tuning.apply_upgrade(AsterTurretTuning.Path.SPECIAL_AMMO)
	_check(is_equal_approx(tuning.penetration(), 120.0), "piercing ammunition stacks with all five ranks")

	var pivot := stinger._head.global_position
	var near := _fixed(Kind.GROUND, stinger.global_position.x + 0.35, 39, 0.6)
	var far := _fixed(Kind.SHOOTER, stinger.global_position.x + 2.05, 43, 0.6)
	near.max_hp = 9900
	far.hp = 5
	_check(stinger._find_enemy([near, far], pivot) == far, "more armor beats both maximum and current HP")
	var airborne: Array[AsterBug] = []
	for kind in [Kind.FLYER, Kind.KAMIKAZE, Kind.TRANSPORTER]:
		airborne.append(_fixed(kind, 1, 48, 10.0))
	var passenger := _fixed(Kind.RAM, 2, 48, 8.0)
	passenger.state = &"carried"
	airborne.append(passenger)
	_check(stinger._find_enemy(airborne, pivot) == null, "Stinger ignores aircraft and passengers")
	passenger.state = &"transport_fall"
	_check(stinger._find_enemy(airborne, pivot) == null, "no lock on a falling passenger")
	stinger.target = passenger
	stinger.rounds = 1
	stinger._search = 0.1
	stinger.tick(1.0 / 60.0, airborne)
	_check(stinger.target == null and stinger.shots_fired == 0, "an old airborne lock cannot fire between scans")
	AsterArt.collider(game, Vector3(6, 8, 0.5), Vector3(stinger.global_position.x + 1, 4, 41), AsterArt.SOLID)
	for tick in 3:
		await physics_frame
	_check(stinger._find_enemy([near, far], pivot) == near, "a screened armored target yields to a clear path")

	var close := _fixed(Kind.TANK, 0, AsterTerrain.FRONT_APPROACH_Z + 6.9)
	var distant := _fixed(Kind.SUPER_TANK, 22, 185)
	distant.velocity = Vector3.FORWARD * 70
	airborne.append(close)
	airborne.append(distant)
	battery._assign(airborne)
	_check(not gun.aim_point.is_finite(), "Dreadnought excludes aircraft, the safety zone and targets outside actual range")
	var tank := _fixed(Kind.TANK, 22, 100)
	var ram := _fixed(Kind.RAM, -12, 72)
	ram.max_hp = 9900
	tank.hp = 1
	battery._assign([ram, tank])
	_check(gun.aim_point.is_finite() and battery._assigned[0] == tank, "Dreadnought prefers the most armored isolated target")
	var flank := _fixed(Kind.GROUND, -10.8, 72)
	battery._assign([ram, flank, tank])
	_check(gun.aim_point.is_finite() and battery._assigned[0] == tank, "a pair does not displace a tank")
	var third := _fixed(Kind.GROUND, -9.6, 72)
	battery._assign([ram, flank, third, tank])
	_check(gun.aim_point.is_finite() and battery._assigned[0] == ram, "a group of three outranks a tank and centers on armor")
	battery._assign([ram])
	_check(gun.aim_point.is_finite() and battery._assigned[0] == ram, "a lone armored ground target needs no escort")

func _incoming_tank() -> void:
	# Skip the long approach but keep the authored route, movement, battery,
	# projectiles and terrain active all the way through impact.
	var route := director._cave_route(0)
	var tank := director.spawn_enemy(route[0], Kind.TANK)
	tank.set_entry_path(route.slice(1), director._cave_throat_points(route))
	for index in range(1, route.size()):
		if route[index].z < 101.0:
			tank.global_position = route[index]
			tank._entry_index = index - 1
			break
	_check(tank.state == &"incoming" and gun.can_hit(tank.hit_point()), "first cave approach is in the open")
	var hp := tank.hp
	var fired_on_approach := false
	for tick in 180:
		await physics_frame
		if not is_instance_valid(tank) or tank.hp < hp:
			break
		if gun.shots_fired > 0 and tank.state == &"incoming":
			fired_on_approach = true
	_check(fired_on_approach and gun.shots_fired == 1, "one Dreadnought fires at an isolated tank on its entry route")
	_check(not is_instance_valid(tank) or tank.hp < hp, "the moving tank takes damage from the first shell")

func _direct_targets() -> void:
	var thresher: AsterTurret = game.get_node("THRESHER_01").turret
	var aa: AsterTurret = game.get_node("DRAGONFLY_03").turret
	var pivot := thresher._head.global_position
	var x := pivot.x
	var shooter := _fixed(Kind.SHOOTER, x, 47)
	var runner := _fixed(Kind.GROUND, x, 44)
	var ram := _fixed(Kind.RAM, x, 40)
	ram.state = &"ram_charge"
	var flyer := _fixed(Kind.FLYER, x, 32, 12) as AsterFlyingBug
	var carrier := _fixed(Kind.TRANSPORTER, x, 31, 12) as AsterSpecialFlyer
	var kamikaze := _fixed(Kind.KAMIKAZE, x, 40, 12)
	_check(thresher._find_enemy([flyer, ram, runner, shooter], pivot) == shooter
		and thresher._find_enemy([flyer, ram, runner], pivot) == runner
		and thresher._find_enemy([flyer, ram], pivot) == ram
		and thresher._find_enemy([flyer], pivot) == flyer, "T1 prioritizes shooters, runners and ground before air")
	var tie := _fixed(Kind.SHOOTER, x, 47)
	_check(thresher._find_enemy([tie, shooter], pivot) == tie
		and thresher._find_enemy([shooter, tie], pivot) == shooter, "equal priority and range retain roster order")
	tie.position.z += 1.0
	_check(thresher._find_enemy([tie, shooter], pivot) == shooter, "nearer target wins inside the same priority")

	pivot = aa._head.global_position
	carrier._passenger = runner
	runner.transport = carrier
	_check(aa._find_enemy([carrier, flyer, shooter], pivot) == flyer, "pickup intent is not cargo")
	aa.target = flyer
	aa.rounds = 1
	aa._search = .10
	aa._shot_timer = .20
	runner.begin_carry()
	aa.tick(1.0 / 60.0, [carrier, flyer, runner])
	_check(aa.target == carrier, "pickup interrupts the T3 scan interval")
	_check(aa._find_enemy([carrier, flyer, runner], pivot) == carrier
		and aa._find_enemy([carrier, flyer, kamikaze], pivot) == kamikaze, "T3 prioritizes kamikazes, then actual passengers")
	carrier._release(.1)
	aa.tick(1.0 / 60.0, [carrier, flyer, runner])
	_check(aa.target == flyer, "drop interrupts the T3 scan interval")
	aa._shot_timer = 0.0
	_check(aa._find_enemy([carrier, flyer, runner], pivot) == flyer, "empty carrier loses priority immediately after drop")
	flyer.damage(flyer._organs[0].hp, Vector3.INF, Vector3.UP, INF, 0)
	flyer.position = runner.position
	aa.target = flyer
	aa.rounds = 1
	aa._search = .10
	aa.tick(1.0 / 60.0, [flyer, runner])
	_check(aa.target == null and aa.shots_fired == 0, "a dead flyer cannot retain a T3 lock between scans")
	aa.rounds = 0
	_check(thresher._find_enemy([ram, flyer], thresher._head.global_position) == ram, "T1 ignores the body and keeps the live target")
	flyer.position = Vector3(stinger.position.x, AsterTerrain.surface_height(stinger.position.x, 40) + .6, 40)
	_check(stinger._find_enemy([flyer], stinger._head.global_position) == null, "T2 ignores the body even at ground level")

	var order: Array[AsterBug] = []
	for kind: int in [Kind.GROUND, Kind.SHOOTER, Kind.CATAPULT, Kind.RAM, Kind.TANK, Kind.SUPER_TANK]:
		var beetle := _fixed(kind, stinger.global_position.x, 40.0 + order.size() * 2.0, .6)
		order.append(beetle)
		_check(stinger._find_enemy(order, stinger._head.global_position) == beetle, "T2 body armour priority " + str(kind))

func _rocket_targets() -> void:
	var bulba: AsterTurret = game.get_node("BULBA_02").turret
	var pivot := bulba._head.global_position
	var x := pivot.x
	var pack := [_fixed(Kind.GROUND, x, 39), _fixed(Kind.GROUND, x + 1.3, 39), _fixed(Kind.SHOOTER, x - 1.2, 39)]
	var ready := _fixed(Kind.CATAPULT, x + 12, 46)
	var throwing := _fixed(Kind.CATAPULT, x - 12, 47)
	throwing.state = &"catapult_dig"
	_check(bulba._find_enemy(pack + [ready], pivot) == ready and bulba._find_enemy(pack + [ready, throwing], pivot) == throwing,
		"T4 ranks armed catapults above groups and prefers one preparing its throw")
	for organ in throwing._organs:
		if organ.zone == AsterDamage.Zone.TAIL:
			throwing._damage_organ(organ, organ.hp)
	_check(bulba._find_enemy(pack + [throwing], pivot) in pack, "loss of the catapult tail removes its special priority")
	var route := director._cave_route(0)
	var marcher := _fixed(Kind.GROUND, x, 49)
	marcher.set_entry_path(route.slice(1), director._cave_throat_points(route))
	var cargo := _fixed(Kind.GROUND, x, 49)
	var falling := _fixed(Kind.GROUND, x, 49)
	cargo.begin_carry()
	falling.release_from_transport(Vector3.ZERO, .1)
	var flyer := _fixed(Kind.FLYER, x, 49, 8)
	var excluded := [marcher, cargo, falling, flyer]
	_check(marcher._confined_entry_points > 0 and bulba._find_enemy(excluded, pivot) == null
		and director.ground_clusters(excluded, 25.0).is_empty(), "T4 excludes the confined throat, aircraft, carried and falling passengers as centres and neighbours")
	marcher._entry_index = marcher._confined_entry_points
	_check(bulba._find_enemy(excluded, pivot) == marcher and director.ground_clusters(excluded, 25.0)[marcher] == 1,
		"open incoming targets count before their final waypoint")
	var edge := pivot.distance_to(marcher.hit_point())
	var fringe := _fixed(Kind.GROUND, x, 51)
	var close := _fixed(Kind.GROUND, x, 40)
	_check(bulba._find_enemy([marcher, fringe], pivot, null, edge - .01) == null
		and bulba._find_enemy([close, marcher, fringe], pivot, null, edge + .01) == marcher, "a valid neighbour just beyond range contributes to an in-range centre")
	game.daylight.storm_strength = 1.0
	_check(bulba._find_enemy([marcher], pivot) == null, "T4 respects the storm detection limit")
	ready.velocity = Vector3.BACK * 4.0
	_check(bulba._find_enemy([ready, close], pivot, null, pivot.distance_to(ready.hit_point()) + .1) == close,
		"T4 skips a lead point outside storm range and targets an accessible group")
	ready.velocity = Vector3.ZERO
	game.daylight.storm_strength = 0.0
	game.balance.bulba_group_minimum = 3
	_check(bulba._find_enemy([marcher, fringe], pivot) == null and bulba._find_enemy(pack, pivot) in pack
		and bulba._find_enemy([ready], pivot) == ready, "T4 threshold comparison keeps armed catapults and excludes isolated marchers")
	game.balance.bulba_group_minimum = 1
	var other := [_fixed(Kind.GROUND, x + 10, 39), _fixed(Kind.GROUND, x + 11.3, 39), _fixed(Kind.GROUND, x + 8.8, 39)]
	var ground: Vector3 = pack[0].global_position
	game.ballistics.fire_rocket(pivot, ground, 67, 4.2, 10)
	_check(bulba._find_enemy(pack + other, pivot) in other and bulba._find_enemy(pack, pivot) in pack,
		"T4 assigns an uncovered group first but allows reinforcement")
	var screen := AsterArt.collider(game, Vector3(5, 120, .5), ready.global_position + Vector3(0, 40, -4), AsterArt.SOLID)
	for tick in 3:
		await physics_frame
	_check(bulba._find_enemy([ready, close], pivot) == close, "an impassable rocket arc yields to a clear second target")
	screen.queue_free()

func _battery_targets() -> void:
	const Shell = AsterSupply.Ammo.DREADNOUGHT
	var warehouse: AsterSupply = game.warehouse
	var start := warehouse.stock(Shell)
	var runner := _fixed(Kind.GROUND, -12, 72)
	var shooter := _fixed(Kind.SHOOTER, -10.8, 72)
	var third := _fixed(Kind.GROUND, -9.6, 72)
	var large: Array[AsterBug] = [runner, shooter, third, _fixed(Kind.GROUND, -12, 74), _fixed(Kind.GROUND, -11, 74)]
	battery.tick(.25, [runner])
	battery.tick(.25, [shooter])
	battery.tick(.25, [runner, shooter])
	_check(not gun.aim_point.is_finite() and gun.rounds == gun.capacity(), "single light bugs or a pair never trigger a shot")
	game.balance.barrage_group_minimum = 5
	battery.tick(.25, [runner, shooter, third])
	_check(not gun.aim_point.is_finite(), "comparison at five rejects a trio")
	battery.tick(.25, large)
	_check(gun.aim_point.is_finite(), "comparison at five accepts five")
	battery.tick(.25, [])
	game.balance.barrage_group_minimum = 3
	var heavy := _fixed(Kind.RAM, 22, 100)
	var catapult := _fixed(Kind.CATAPULT, 23.2, 100)
	var giant := _fixed(Kind.SUPER_TANK, 10, 90)
	var mixed: Array[AsterBug] = large.duplicate()
	mixed.append_array([heavy, catapult, _fixed(Kind.GROUND, 24.4, 100)])
	battery.tick(.25, mixed)
	_check(gun.aim_point.is_finite() and battery._assigned[0] == heavy, "a concentration of heavies beats a larger light group")
	mixed.append(giant)
	battery.tick(.25, mixed)
	_check(gun.aim_point.is_finite() and battery._assigned[0] == giant, "a single super tank outranks a heavy group")
	battery.tick(.25, [catapult])
	_check(gun.aim_point.is_finite() and battery._assigned[0] == catapult, "an isolated catapult remains eligible")
	battery.tick(.25, [])
	gun.rounds = 0
	battery.tick(.25, large)
	_check(not gun.aim_point.is_finite() and gun.shots_fired == 0 and not battery.can_engage(), "empty gun waits for delivery")
	gun.rounds = 1
	battery.tick(.25, [runner, shooter, third])
	_check(gun.aim_point.is_finite() and gun.rounds == 1, "one shell is sufficient for a target lock")
	battery.tick(1.0, [runner, shooter])
	_check(not gun.aim_point.is_finite() and gun.rounds == 1 and gun.cooldown == 0.0,
		"dispersion on the alignment tick cancels the shot without reload")
	battery.tick(.25, [runner, shooter, third])
	battery.tick(1.0, [runner, shooter, third])
	_check(gun.shots_fired == 1 and gun.rounds == 0 and warehouse.stock(Shell) == start, "one shot spends exactly the last loaded shell")
	_check(gun.start_drone_reload(2) == 2, "fresh delivery accepted during cooldown")
	battery.tick(2.11, large)
	_check(gun.shots_fired == 1 and gun.rounds == 2 and is_equal_approx(gun.cooldown, 27.89), "delivery never triggers a follow-up volley or resets cooldown")
	battery.tick(27.88, large)
	_check(gun.shots_fired == 1 and not gun.ready_to_fire(), "stock cooldown lasts thirty seconds")
	battery.tick(.01, [runner, shooter])
	_check(gun.shots_fired == 1 and gun.rounds == 2, "the next firing tick excludes a disbanded group")

func _incoming_rocket() -> void:
	var bulba: AsterTurret = game.get_node("BULBA_02").turret
	for rank in range(5):
		bulba.tuning.apply_upgrade(AsterTurretTuning.Path.RANGE)
	var route := director._cave_route(0)
	var bug := director.spawn_enemy(route[0], Kind.GROUND)
	bug.set_entry_path(route.slice(1), director._cave_throat_points(route))
	for index in range(1, route.size()):
		if route[index].z < 101.0:
			bug.global_position = route[index]
			bug._entry_index = index - 1
			break
	bulba.rounds = 3
	for tick in 100:
		await physics_frame
		if bulba.shots_fired > 0:
			break
	_check(bug.state == &"incoming" and bulba.shots_fired == 1 and bulba._salvo_left == 2,
		"a real T4 launch occurs while the target is still following its cave approach")
	var aim := bulba._salvo_aim
	for tick in 45:
		await physics_frame
	_check(bulba.shots_fired == 3 and bulba.rounds == 0 and bulba._salvo_aim == aim, "all three launches share the initial aim and consume exactly three rockets")

func _run() -> void:
	seed(723)
	await _fresh()
	await _priorities()
	await _fresh()
	game.set_physics_process(false)
	_direct_targets()
	await _rocket_targets()
	_battery_targets()
	await _fresh()
	await _incoming_rocket()
	await _fresh()
	await _incoming_tank()
	current_scene = null
	game.free()
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	print("ASTER ARMOR TARGETS failures=", failures)
	quit(int(failures > 0))
