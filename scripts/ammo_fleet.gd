class_name AsterAmmoFleet
extends Node3D

const Station = AsterEngineeringTuning.Station

var station_tuning: AsterEngineeringTuning
var orders: Array[float] = []
var production_left := 0.0
var drones: Array[AsterAmmoDrone] = []
var _game: Node
var _next_number := 1
var _dispatch_left := 0.0
var _assembly: MeshInstance3D

func setup(game: Node) -> void:
	_game = game
	station_tuning = AsterEngineeringTuning.new(game.balance, true, true)
	_assembly = AsterModels.attach(self, &"drone", AsterTerrain.DRONE_STRIP + Vector3(0, .13, -2.45), Vector3.ONE, false)
	_assembly.hide()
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

func population() -> int:
	return drones.size() + orders.size()

func enqueue(available_funds: int) -> bool:
	if population() >= _game.balance.drone_limit or available_funds < station_tuning.stat(Station.PRICE):
		return false
	orders.append(station_tuning.stat(Station.PRODUCTION))
	if orders.size() == 1:
		production_left = orders[0]
		_assembly.scale.y = 0.15
		_assembly.show()
	return true

func _produce(delta: float) -> void:
	if orders.is_empty():
		return
	production_left = maxf(0.0, production_left - delta)
	_assembly.scale.y = lerpf(0.15, 1.0, 1.0 - production_left / orders[0])
	if production_left <= 0.00001:
		orders.pop_front()
		add_drone()
		_assembly.visible = not orders.is_empty()
		production_left = orders[0] if not orders.is_empty() else 0.0

func tick(delta: float) -> void:
	_produce(delta)
	for drone in drones:
		drone.tick(delta)
	_dispatch_left -= delta
	if _dispatch_left > 0.0:
		return
	_dispatch_left = 0.22
	for drone in drones:
		if drone.flight == AsterAmmoDrone.Flight.PARKED and not drone.servicing():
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
