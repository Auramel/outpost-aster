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
	game.balance.initial_turrets = PackedInt32Array([0, 1, 0, 0])
	game.balance.engineer_initial_count = 0
	root.add_child(game)
	current_scene = game
	director = game.assault
	director.set_physics_process(false)
	game.ammo_fleet.process_mode = Node.PROCESS_MODE_DISABLED
	stinger = game.turrets[0]
	stinger.rounds = 0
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
	var levels := [48.0, 50.4, 54.0, 58.8, 64.8, 72.0]
	for rank in levels.size():
		if rank > 0:
			tuning.apply_upgrade(AsterTurretTuning.StingerPath.PENETRATION)
		_check(is_equal_approx(tuning.penetration(), levels[rank]), "Stinger penetration rank %d" % rank)
	tuning.apply_upgrade(AsterTurretTuning.Path.SPECIAL_AMMO)
	_check(is_equal_approx(tuning.penetration(), 112.0), "piercing ammunition stacks with all five ranks")

	var pivot := stinger._head.global_position
	var near := _fixed(Kind.GROUND, 0.35, 39, 0.6)
	var far := _fixed(Kind.SHOOTER, 2.05, 43, 0.6)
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
	AsterArt.collider(game, Vector3(6, 8, 0.5), Vector3(1, 4, 41), AsterArt.SOLID)
	for tick in 3:
		await physics_frame
	_check(stinger._find_enemy([near, far], pivot) == near, "a screened armored target yields to a clear path")

	var close := _fixed(Kind.TANK, 0, AsterTerrain.FRONT_APPROACH_Z + 6.9)
	var distant := _fixed(Kind.SUPER_TANK, 22, 185)
	distant.velocity = Vector3.FORWARD * 70
	airborne.append(close)
	airborne.append(distant)
	battery.tick(0.25, airborne)
	_check(not battery.active, "Dreadnought excludes aircraft, the safety zone and targets outside actual range")
	var tank := _fixed(Kind.TANK, 22, 100)
	var ram := _fixed(Kind.RAM, -12, 72)
	ram.max_hp = 9900
	tank.hp = 1
	battery.tick(0.25, [ram, tank])
	_check(battery.active and battery._assigned[0] == tank, "Dreadnought prefers the most armored isolated target")
	var flank := _fixed(Kind.GROUND, -10.8, 72)
	battery.tick(0.25, [ram, flank, tank])
	_check(battery.active and battery._assigned[0] == tank, "a pair does not displace a tank")
	var third := _fixed(Kind.GROUND, -9.6, 72)
	battery.tick(0.25, [ram, flank, third, tank])
	_check(battery.active and battery._assigned[0] == ram, "a group of three outranks a tank and centers on armor")
	battery.tick(0.25, [ram])
	_check(battery.active and battery._assigned[0] == ram, "a lone armored ground target needs no escort")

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
	_check(not is_instance_valid(tank) or tank.hp < hp, "the moving tank takes damage from the first salvo")

func _run() -> void:
	seed(723)
	await _fresh()
	await _priorities()
	await _fresh()
	await _incoming_tank()
	current_scene = null
	game.free()
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	print("ASTER ARMOR TARGETS failures=", failures)
	quit(int(failures > 0))
