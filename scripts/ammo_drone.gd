class_name AsterAmmoDrone
extends Node3D

signal destroyed(drone: AsterAmmoDrone)

enum Flight { PARKED, OUTBOUND, LOADING, INBOUND, RETURNING }

const Config := preload("res://scripts/fleet_config.gd")
const Models := preload("res://scripts/fleet_models.gd")

var flight := Flight.PARKED
var sand := preload("res://scripts/drone_weather.gd").new()
var payload := 0
var flights_completed := 0
var turret: Node3D
var parking_slot: int
var title: String
var hp: float
var max_hp: float
var _game: Node
var _supply: Node3D
var upgrades: AsterDroneTuning
var _warehouse: AsterSupply
var _altitude: float
var _home: Vector3
var _pickup_offset := Vector3.ZERO
var _route := PackedVector3Array()
var _waypoint := 0
var _side_approach := Vector3.INF
var _loading := 0.0
var _crate: MeshInstance3D
var _kind := 0
var _handoff := 0.0

func setup(game: Node, index: int, number: int) -> void:
	_game = game
	_supply = game.supply
	upgrades = game.drone_tuning
	_warehouse = game.warehouse
	parking_slot = index
	title = "Курьер-%02d" % number
	max_hp = upgrades.stat(AsterDroneTuning.Path.HP)
	hp = max_hp
	AsterArt.collider(self, Vector3(1.15, .66, .64), Vector3.ZERO, AsterArt.TARGET, self, true)
	_altitude = 25.8 + float(index) * .31
	_home = parking(index)
	_pickup_offset = AsterOutpost.WAREHOUSE_LANDING + port(index)
	var rig := Models.build(self, Models.Kind.LOADER)
	AsterOperatorSurface.charger(self)
	_crate = rig.get_node("Parcel")
	_crate.hide()
	global_position = _dock()
	rotation.y = PI
	Models.bind(rig, Models.Kind.LOADER, upgrades)
	upgrades.upgraded.connect(_upgrade)

static func _grid(index: int, spacing: Vector3) -> Vector3:
	var column := float(index % Config.LOADER_COLUMNS) - float(Config.LOADER_COLUMNS - 1) * .5
	var row := .5 - floorf(float(index) / Config.LOADER_COLUMNS)
	return Vector3(column, 1, row) * spacing

static func parking(index: int) -> Vector3:
	return AsterTerrain.DRONE_STRIP + _grid(index, Config.LOADER_PITCH)

static func port(index: int) -> Vector3:
	return Config.LOADER_PORT + _grid(index, Config.LOADER_BERTH)

func _upgrade(path: int, _level: int) -> void:
	if path == AsterDroneTuning.Path.HP and hp > 0.0:
		var previous := max_hp
		max_hp = upgrades.stat(path)
		hp += max_hp - previous

func _dock() -> Vector3:
	return _home

func _turret_dock() -> Vector3:
	if turret.has_method(&"ammo_point"):
		return turret.ammo_point()
	var pad := AsterTurretKit.DRONE_PAD if turret.tuning.type == AsterTurretTuning.Type.THRESHER else Vector3(1.33, 0.15, -0.96)
	# Keep the suspended crate clear of the observation cabin's raised rim.
	var lift := .59 if turret.tuning.type == AsterTurretTuning.Type.DRAGONFLY else .24
	return turret.global_position + turret.global_basis * pad + Vector3.UP * lift

func _pickup() -> Vector3:
	return _supply.global_position + _pickup_offset

func _depart(destination: Vector3, next: Flight) -> void:
	var launching := flight == Flight.PARKED and next == Flight.OUTBOUND
	# Roofs above the second tier require a lateral approach to the loading port.
	# Reverse that same leg on departure, including an interrupted handoff.
	var takeoff := global_position
	var approach := destination
	if next == Flight.INBOUND:
		var undercarriage := Vector3.DOWN * .32
		approach = _game.engineering.flight_column(destination + undercarriage) - undercarriage
		if not approach.is_finite():
			cancel_delivery()
			return
	elif flight == Flight.INBOUND and _side_approach.is_finite() and _waypoint >= _route.size() - 1:
		takeoff = _side_approach
	_side_approach = Vector3.INF
	flight = next
	_route.clear()
	if not takeoff.is_equal_approx(global_position):
		_route.append(takeoff)
	_route.append(Vector3(takeoff.x, _altitude, takeoff.z))
	_route.append(Vector3(approach.x, _altitude, approach.z))
	_route.append(approach)
	if not approach.is_equal_approx(destination):
		_side_approach = approach
		_route.append(destination)
	_waypoint = 0
	if launching:
		_game.machine_audio.play_event(self, AsterAudio03Bank.DRONE, &"launch")

func _advance(delta: float) -> bool:
	var point := _route[_waypoint]
	var travel := point - global_position
	var horizontal := AsterArt.horizontal(travel)
	if horizontal.length_squared() > 0.045:
		var yaw := atan2(-horizontal.x, -horizontal.z)
		rotation.y = rotate_toward(rotation.y, yaw, delta * 7.0)
	global_position = global_position.move_toward(point, sand.speed(travel, upgrades.stat(AsterDroneTuning.Path.SPEED)) * delta)
	if global_position.distance_squared_to(point) < 0.0001:
		_waypoint += 1
	return _waypoint >= _route.size()

func dispatch(target: Node3D) -> void:
	turret = target
	target.delivery_drone = self
	_depart(_pickup(), Flight.OUTBOUND)

func _release_target() -> void:
	if is_instance_valid(turret) and turret.delivery_drone == self:
		turret.delivery_drone = null
	turret = null

func cancel_delivery() -> void:
	if payload > 0:
		_warehouse.return_rounds(_kind, payload)
	payload = 0
	_crate.hide()
	_release_target()
	_depart(_dock(), Flight.RETURNING)

func damage(amount: float, penetration := 0.0) -> void:
	if hp <= 0.0 or amount <= 0.0:
		return
	var previous := hp
	hp = maxf(0.0, hp - AsterDamage.after_armor(amount, upgrades.stat(AsterDroneTuning.Path.ARMOR), penetration))
	if hp < previous:
		_game.machine_audio.damage(self, hp == 0.0)
	if hp == 0.0:
		payload = 0
		_release_target()
		_game.effects.impact(global_position, Vector3.UP)
		destroyed.emit(self)
		queue_free()

func repair(amount: float) -> bool:
	if hp <= 0.0 or hp >= max_hp or amount <= 0.0:
		return false
	hp = minf(max_hp, hp + amount)
	return true

func attack_position() -> Vector3:
	return global_position

func closest_point(point: Vector3) -> Vector3:
	return global_position + (point - global_position).limit_length(.37)

func servicing() -> bool:
	return flight == Flight.PARKED and hp < max_hp

func tick(delta: float) -> void:
	if sand.update(self, _game, delta, flight != Flight.PARKED):
		return
	if flight == Flight.PARKED:
		if servicing():
			var rate: float = _game.ammo_fleet.station_tuning.stat(AsterEngineeringTuning.Station.HEAL)
			repair(rate * delta)
		return
	if flight != Flight.RETURNING and (not is_instance_valid(turret) or (turret is AsterTurret and turret.rebuilding)):
		cancel_delivery()
		return
	match flight:
		Flight.OUTBOUND:
			if _advance(delta):
				flight = Flight.LOADING
				_loading = _game.ammo_fleet.station_tuning.stat(AsterEngineeringTuning.Station.LOADING)
		Flight.LOADING:
			_loading -= delta
			if _loading <= 0.0:
				var kind: AsterTurretTuning.Type = turret.tuning.type
				var stock: Vector2i = turret.drone_stock()
				var requested := mini(upgrades.payload_for(kind), stock.y - stock.x)
				payload = _warehouse.take(kind, requested)
				if payload == 0:
					cancel_delivery()
					return
				_kind = kind
				_handoff = Config.HANDOFF_TIME
				_crate.position.y = -.1086
				_crate.show()
				_game.machine_audio.play_event(self, AsterAudio03Bank.DRONE, &"pickup")
				_depart(_turret_dock(), Flight.INBOUND)
		Flight.INBOUND:
			if _waypoint >= _route.size() or _advance(delta):
				_handoff = maxf(0.0, _handoff - delta)
				_crate.position.y = -.1086 - .34 * (1.0 - _handoff / Config.HANDOFF_TIME)
				if _handoff > 0.0:
					return
				var received: int = turret.start_drone_reload(payload)
				if received < payload:
					_warehouse.return_rounds(_kind, payload - received)
				if received > 0:
					flights_completed += 1
					_game.machine_audio.play_event(self, AsterAudio03Bank.DRONE, &"handoff")
				payload = 0
				_crate.hide()
				_release_target()
				_depart(_dock(), Flight.RETURNING)
		Flight.RETURNING:
			if _advance(delta):
				if payload:
					_warehouse.return_rounds(_kind, payload)
					payload = 0
					_crate.hide()
				flight = Flight.PARKED
				rotation.y = PI
				_game.machine_audio.play_event(self, AsterAudio03Bank.DRONE, &"dock")
