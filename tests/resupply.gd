extends SceneTree

const OUTPOST := preload("res://scenes/outpost.tscn")
const Type = AsterTurretTuning.Type
const Path = AsterTurretTuning.Path
const Support = AsterTurretTuning.SupportPath
const Load = AsterDroneTuning.Path
const Flight = AsterAmmoDrone.Flight
const T5 := Type.DREADNOUGHT

var game: Node
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	seed(723)
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-resupply-%d.cfg" % OS.get_process_id())
	game = OUTPOST.instantiate()
	game.balance = game.balance.duplicate()
	game.balance.initial_turrets = PackedInt32Array([0, 0, 1, 0])
	game.balance.first_storm_delay = Vector2(10000, 10000)
	root.add_child(game)
	current_scene = game
	game.assault.set_physics_process(false)
	for tick in 6:
		await physics_frame
	await _dragonfly()
	await _deliveries()
	current_scene = null
	game.free()
	# As in armory_supply, let the audio thread release the last delivery.
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	print("ASTER RESUPPLY checks=", checks, " failures=", failures)
	quit(int(failures > 0))

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)

func _until(condition: Callable, frames := 1200) -> bool:
	for tick in frames:
		if condition.call():
			return true
		await physics_frame
	return condition.call()

func _dragonfly() -> void:
	var mount: AsterTurret = game.turrets[0]
	var pivot := mount._head.global_position
	var direction := Vector3(0, .09, 1).normalized()
	var flyer: AsterBug = game.assault.spawn_enemy(pivot + direction * 170.0, AsterBug.Kind.FLYER)
	flyer.set_physics_process(false)
	flyer.global_position += pivot + direction * 170.0 - flyer.hit_point()
	var ranges := [64.0, 74.7, 90.75, 112.15, 138.9, 171.0]
	for rank in range(ranges.size()):
		if rank > 0:
			mount.tuning.apply_upgrade(Path.RANGE)
			mount.tuning.apply_upgrade(Path.STABILITY)
		_check(is_equal_approx(mount.detection_range(), ranges[rank]), "T-3 detection rank %d" % rank)
		_check((mount._find_enemy([flyer], pivot) == flyer) == (rank == 5), "T-3 acquisition at 170 m, rank %d" % rank)
	flyer.global_position += direction * 1.1
	_check(mount._find_enemy([flyer], pivot) == null and flyer not in game.command_contacts(), "171.1 m is out of range")
	flyer.global_position -= direction * 1.1
	game.daylight.storm_strength = 1.0
	_check(mount._find_enemy([flyer], pivot) == null, "storm still limits the fully tuned gun")
	game.daylight.storm_strength = 0.0
	var hp := flyer.hp
	var rounds := mount.rounds
	_check(flyer in game.command_contacts(), "the command map shares T-3 detection")
	var contact := await _until(func() -> bool: return flyer.hp < hp, 240)
	_check(contact and mount.shots_fired > 0 and rounds - mount.rounds == mount.shots_fired, "physical hit and ammunition use at 170 m")
	print("ASTER T3 distance=", pivot.distance_to(flyer.hit_point()), " max=", mount.detection_range(),
		" shots=", mount.shots_fired, " damage=", hp - flyer.hp)
	flyer.damage(flyer.hp, Vector3.INF, Vector3.UP, INF)

func _deliveries() -> void:
	var warehouse: AsterSupply = game.warehouse
	var tuning: AsterDroneTuning = game.drone_tuning
	var drones: Array[AsterAmmoDrone] = game.ammo_fleet.drones
	var stock := warehouse.stock(T5)
	for site: AsterTurretSite in game.turret_sites:
		if site.type == T5:
			site.begin()
			site.repair(game.balance.construction_work[T5])
	var first: AsterDreadnought = game.dreadnoughts[0]
	var second: AsterDreadnought = game.dreadnoughts[1]
	_check(stock - warehouse.stock(T5) == 12 and first.rounds == 6 and second.rounds == 6, "construction draws both magazines once")
	stock = warehouse.stock(T5)
	first.rounds -= 1
	_check(await _until(func() -> bool: return first.delivery_drone != null, 30)
		and warehouse.stock(T5) == stock, "dispatch reserves the gun, not the shell")
	var drone := first.delivery_drone
	if drone == null:
		return
	_check(await _until(func() -> bool: return drone.flight == Flight.INBOUND)
		and drone.payload == 1 and warehouse.stock(T5) == stock - 1, "stock loader takes one T-5 shell at pickup")
	_check(await _until(func() -> bool: return first.reload_left > 0.0)
		and first.rounds == 5 and not first.ready_to_fire() and drone.global_position.is_equal_approx(first.ammo_point()),
		"handoff at the roof mount interrupts firing until reload completes")
	_check(await _until(func() -> bool: return drone.flight == Flight.PARKED and first.ready_to_fire())
		and first.rounds == 6 and drone.flights_completed == 1, "stock delivery restores the missing shell")
	for rank in range(1, 6):
		tuning.apply_upgrade(Load.PAYLOAD)
		_check(tuning.payload_for(T5) == rank + 1, "one more T-5 shell at rank %d" % rank)
	first.rounds = 0
	second.rounds = 3
	stock = warehouse.stock(T5)
	_check(await _until(func() -> bool: return first.delivery_drone != null and second.delivery_drone != null, 30)
		and first.delivery_drone != second.delivery_drone, "two different loaders serve the empty and half-full guns")
	_check(await _until(func() -> bool: return first.rounds == 6 and second.rounds == 6)
		and warehouse.stock(T5) == stock - 9, "each upgraded delivery is limited to the receiving magazine")
	_check(await _until(func() -> bool: return drones[0].flight == Flight.PARKED and drones[1].flight == Flight.PARKED)
		and drones[0].flights_completed + drones[1].flights_completed == 3, "one trip per gun, including the partial refill")
	print("ASTER T5 flights=", drones[0].flights_completed + drones[1].flights_completed,
		" stock=", warehouse.stock(T5), " magazines=", [first.rounds, second.rounds])
	warehouse.take(T5, warehouse.stock(T5) - 2)
	second.rounds = 0
	_check(await _until(func() -> bool: return second.delivery_drone != null and second.delivery_drone.payload == 2)
		and warehouse.stock(T5) == 0, "last two shells form a partial load")
	if second.delivery_drone != null:
		second.delivery_drone.cancel_delivery()
		_check(second.delivery_drone == null and warehouse.stock(T5) == 2 and second.rounds == 0, "cancellation releases the gun and returns both shells")
	_check(await _until(func() -> bool: return second.rounds > 0)
		and second.rounds == 2 and warehouse.stock(T5) == 0, "redispatch delivers the exact remaining stock")
	await _magazines(first, second)

func _magazines(first: AsterDreadnought, second: AsterDreadnought) -> void:
	var warehouse: AsterSupply = game.warehouse
	var tuning := first.tuning
	var capacities := [6, 7, 9, 11, 13, 16]
	_check(first.capacity() == 6 and second.capacity() == 6, "base T-5 magazine")
	for rank in range(1, capacities.size()):
		var before := Vector3i(first.rounds, second.rounds, warehouse.stock(T5))
		_check(tuning.apply_upgrade(Support.CAPACITY) and first.capacity() == capacities[rank] and second.capacity() == capacities[rank]
			and before == Vector3i(first.rounds, second.rounds, warehouse.stock(T5)), "capacity rank %d creates no ammunition" % rank)
		match rank:
			1:
				warehouse.return_rounds(T5, 23)
				_check(await _until(func() -> bool: return second.delivery_drone != null and second.delivery_drone.payload == 5)
					and first.delivery_drone == null, "a 7-round magazine with two shells requests only five")
			2:
				_check(await _until(func() -> bool: return second.rounds == 7)
					and warehouse.stock(T5) == 18, "capacity change during flight preserves the loaded quantity")
			3:
				for tick in 30:
					await physics_frame
				_check(first.delivery_drone == null and second.delivery_drone == null,
					"five and four vacancies are below the six-shell threshold at capacity 11")
			4:
				_check(await _until(func() -> bool: return first.delivery_drone != null and second.delivery_drone != null)
					and await _until(func() -> bool: return first.reload_left > 0.0 or second.reload_left > 0.0),
					"both expanded magazines call loaders once a full load fits")
			5:
				_check(await _until(func() -> bool: return first.rounds == 12 and second.rounds == 13)
					and warehouse.stock(T5) == 6, "capacity increase during reload preserves both deliveries")
				second.rounds = 10
				_check(await _until(func() -> bool: return second.rounds == 16)
					and first.rounds == 12 and warehouse.stock(T5) == 0, "a six-shell delivery tops up the 16-round magazine")
	print("ASTER T5 capacities=", capacities, " stock=", warehouse.stock(T5), " magazines=", [first.rounds, second.rounds])
