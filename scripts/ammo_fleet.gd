class_name AsterAmmoFleet
extends Node3D

const Config := preload("res://scripts/fleet_config.gd")
const Models := preload("res://scripts/fleet_models.gd")
const Station = AsterEngineeringTuning.Station

var station_tuning: AsterEngineeringTuning
var orders: Array[float] = []
var production_left := 0.0
var drones: Array[AsterAmmoDrone] = []
var _game: Node
var _next_number := 1
var _dispatch_left := 0.0
var _assembly: Node3D

func setup(game: Node) -> void:
	_game = game
	station_tuning = AsterEngineeringTuning.new(game.balance, true, true)
	_assembly = Node3D.new()
	add_child(_assembly)
	var rig := Models.build(_assembly, Models.Kind.LOADER)
	Models.bind(rig, Models.Kind.LOADER, game.drone_tuning)
	rig.position.y = Config.LOADER_PITCH.y
	_assembly.position = AsterTerrain.DRONE_STRIP + Vector3(0, .04, -2.45)
	_assembly.hide()
	AsterOperatorSurface.charger(rig)
	Models.lamp(self, Vector3(26.65, 16.25, -3.76), Vector3.RIGHT, 8.)
	Models.lamp(self, Vector3(35.94, 16.25, .66), Vector3.LEFT, 9.)
	game.daylight.add_fixtures(self)
	for index in game.balance.drone_limit:
		Models.berth(self, AsterAmmoDrone.parking(index) - Vector3.UP * .42, 1.37, .82, Models.Kind.LOADER)
	for index in range(game.balance.drone_initial_count):
		add_drone()

func add_drone() -> bool:
	if population() >= _game.balance.drone_limit:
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

func complete_for_test() -> void:
	orders.clear()
	production_left = 0.0
	_assembly.hide()
	for drone in drones:
		if is_instance_valid(drone.turret):
			drone.cancel_delivery()
		drone.repair(drone.max_hp)
	for slot in range(drones.size(), _game.balance.drone_limit):
		add_drone()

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
	# Dispatch reserves only the destination. Stock changes on pickup.
	# Insertion order preserves the original tie-break for every drone.
	var demand: Dictionary[Node3D, float] = {}
	var planned := false
	for drone in drones:
		if drone.flight != AsterAmmoDrone.Flight.PARKED or drone.servicing():
			continue
		if not planned:
			_collect_demand(_game.turrets, demand)
			_collect_demand(_game.dreadnoughts, demand)
			_collect_demand(_game.player.emplacements, demand)
			planned = true
		if demand.is_empty():
			break
		var target := _next_delivery(drone, demand)
		if target != null:
			drone.dispatch(target)
			demand.erase(target)

func _collect_demand(mounts: Array, demand: Dictionary[Node3D, float]) -> void:
	for turret: Node3D in mounts:
		if is_instance_valid(turret.delivery_drone):
			continue
		var kind: AsterTurretTuning.Type = turret.tuning.type
		# Current and maximum in the receiving store (belt reserve for KP-12).
		var stock: Vector2i = turret.drone_stock()
		var payload: int = mini(_game.drone_tuning.payload_for(kind), stock.y)
		var available: int = mini(payload, _game.warehouse.stock(kind))
		if not turret.needs_drone_ammo(available):
			continue
		demand[turret] = float(stock.x) / stock.y

func _next_delivery(drone: AsterAmmoDrone, demand: Dictionary[Node3D, float]) -> Node3D:
	var chosen: Node3D
	var least_filled := INF
	var shortest := INF
	var origin := drone.global_position
	for turret: Node3D in demand:
		var fill := demand[turret]
		var distance := origin.distance_squared_to(turret.global_position)
		if fill < least_filled or (is_equal_approx(fill, least_filled) and distance < shortest):
			chosen = turret
			least_filled = fill
			shortest = distance
	return chosen
