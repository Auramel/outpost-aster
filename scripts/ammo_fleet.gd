class_name AsterAmmoFleet
extends Node3D

var drones: Array[AsterAmmoDrone] = []
var _game: Node
var _next_number := 1
var _dispatch_left := 0.0

func setup(game: Node) -> void:
	_game = game
	for index in range(game.balance.drone_initial_count):
		add_drone()

func add_drone() -> bool:
	if drones.size() >= _game.balance.drone_limit:
		return false
	var parking := 0
	while drones.any(func(drone: AsterAmmoDrone) -> bool: return drone.parking_slot == parking):
		parking += 1
	var drone := AsterAmmoDrone.new()
	add_child(drone)
	drone.setup(_game, parking, _next_number)
	_next_number += 1
	drones.append(drone)
	drone.destroyed.connect(_lost_drone)
	_dispatch_left = 0.0
	return true

func _lost_drone(drone: AsterAmmoDrone) -> void:
	drones.erase(drone)
	_dispatch_left = 0.0
	_game.notify("%s уничтожен" % drone.title)

func tick(delta: float) -> void:
	for drone in drones:
		drone.tick(delta)
	_dispatch_left -= delta
	if _dispatch_left > 0.0:
		return
	_dispatch_left = 0.22
	for drone in drones:
		if drone.flight == AsterAmmoDrone.Flight.PARKED:
			var target := _next_delivery(drone)
			if target != null:
				drone.dispatch(target)

func _next_delivery(drone: AsterAmmoDrone) -> AsterTurret:
	var chosen: AsterTurret
	var least_filled := INF
	var shortest := INF
	for turret: AsterTurret in _game.turrets:
		if is_instance_valid(turret.delivery_drone):
			continue
		var kind := turret.tuning.type
		var payload: int = mini(_game.drone_tuning.payload_for(kind), turret.capacity())
		var available: int = mini(payload, _game.warehouse.stock(kind))
		if not turret.needs_drone_ammo(available):
			continue
		var fill := float(turret.rounds) / turret.capacity()
		var distance := drone.global_position.distance_squared_to(turret.global_position)
		if fill < least_filled or (is_equal_approx(fill, least_filled) and distance < shortest):
			chosen = turret
			least_filled = fill
			shortest = distance
	return chosen
