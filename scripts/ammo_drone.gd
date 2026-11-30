class_name AsterAmmoDrone
extends Node3D

enum Flight { PARKED, OUTBOUND, LOADING, INBOUND, RETURNING }

const CRATE_SCALE := Vector3(0.60, 0.64, 0.68)

var flight := Flight.PARKED
var payload := 0
var flights_completed := 0
var _turret: AsterTurret
var _supply: Node3D
var upgrades: AsterDroneTuning
var _warehouse: AsterSupply
var _altitude: float
var _home: Vector3
var _pickup_offset := Vector3.ZERO
var _route := PackedVector3Array()
var _waypoint := 0
var _loading := 0.0
var _rotors: Array[Node3D] = []
var _crate: MeshInstance3D

func setup(turret: AsterTurret, supply: Node3D, index: int, warehouse: AsterSupply, tuning: AsterDroneTuning) -> void:
	_turret = turret
	_supply = supply
	upgrades = tuning
	_warehouse = warehouse
	_altitude = AsterTerrain.DRONE_STRIP.y + 3.35 + float(index % 6) * 0.36
	var column := float(index % 6) - 2.5
	var row := floorf(index / 6.0) - 1.0
	_home = AsterTerrain.DRONE_STRIP + Vector3(column * 0.90, .065, row * 0.91) * AsterTerrain.AMMO_PAD_SCALE
	_pickup_offset = Vector3(column * 0.70, 1.92, -0.95 + row * 0.42)
	AsterModels.attach(self, &"drone", Vector3.ZERO, Vector3.ONE, false)
	for x: float in [-1, 1]:
		for z: float in [-1, 1]:
			var wing := Vector3(0.30 * x, 0.025, 0.27 * z)
			var rotor := Node3D.new()
			rotor.position = wing + Vector3.UP * 0.085
			add_child(rotor)
			_rotors.append(rotor)
			AsterArt.primitive(rotor, "cylinder", Vector3(0.14, 0.062, 0.14), Vector3.ZERO, AsterArt.METAL)
			AsterArt.box(rotor, Vector3(0.32, 0.023, 0.055), Vector3.UP * 0.034, AsterArt.PALE, true)
	_crate = AsterModels.attach(self, &"turret_cartridge", Vector3.DOWN * 0.16, CRATE_SCALE, false)
	_crate.hide()
	global_position = _dock()
	rotation.y = PI
	upgrades.visual_rank_changed.connect(_show_upgrade)
	for path in range(upgrades.path_count()):
		_show_upgrade(path, upgrades.visual_rank(path))

func _show_upgrade(path: int, rank: float) -> void:
	var ratio := rank / AsterTuning.MAX_LEVEL
	match path:
		AsterDroneTuning.Path.PAYLOAD:
			_crate.scale = CRATE_SCALE * lerpf(1.0, 1.58, ratio)
		AsterDroneTuning.Path.SPEED:
			for rotor in _rotors:
				rotor.scale.x = lerpf(1.0, 1.23, ratio)
				rotor.scale.z = rotor.scale.x
		AsterDroneTuning.Path.RELOAD:
			if _turret._kit != null:
				_turret._kit.update_rank(AsterTurretKit.DRONE_DOCK, rank, AsterTuning.MAX_LEVEL)

func _dock() -> Vector3:
	return _home

func _turret_dock() -> Vector3:
	var pad := AsterTurretKit.DRONE_PAD if upgrades.type == AsterTurretTuning.Type.THRESHER else Vector3(1.33, 0.15, -0.96)
	return _turret.global_position + pad + Vector3.UP * 0.24

func _pickup() -> Vector3:
	return _supply.global_position + _pickup_offset

func _depart(destination: Vector3, next: Flight) -> void:
	flight = next
	_route = PackedVector3Array([
		Vector3(global_position.x, _altitude, global_position.z),
		Vector3(destination.x, _altitude, destination.z),
		destination,
	])
	_waypoint = 0

func _advance(delta: float) -> bool:
	var point := _route[_waypoint]
	var travel := point - global_position
	var horizontal := AsterArt.horizontal(travel)
	if horizontal.length_squared() > 0.045:
		var yaw := atan2(-horizontal.x, -horizontal.z)
		rotation.y = rotate_toward(rotation.y, yaw, delta * 7.0)
	global_position = global_position.move_toward(point, upgrades.stat(AsterDroneTuning.Path.SPEED) * delta)
	if global_position.distance_squared_to(point) < 0.0001:
		_waypoint += 1
	return _waypoint >= _route.size()

func stand_down() -> void:
	payload = 0
	_crate.hide()
	flight = Flight.PARKED
	global_position = _dock()
	rotation.y = PI

func _load_limit() -> int:
	return mini(_turret.capacity(), roundi(upgrades.stat(AsterDroneTuning.Path.PAYLOAD)))

func tick(delta: float) -> void:
	if _turret.rebuilding:
		return
	show()
	if flight != Flight.PARKED:
		for index in range(_rotors.size()):
			_rotors[index].rotate_y(delta * (17.0 if index % 2 == 0 else -17.0))
	match flight:
		Flight.PARKED:
			var available := mini(_load_limit(), _warehouse.stock(upgrades.type))
			if _turret.needs_drone_ammo(available):
				_depart(_pickup(), Flight.OUTBOUND)
		Flight.OUTBOUND:
			if _advance(delta):
				flight = Flight.LOADING
				_loading = _warehouse.stat(AsterSupply.Path.LOADING)
		Flight.LOADING:
			_loading -= delta
			if _loading <= 0.0:
				var requested := mini(_load_limit(), _turret.capacity() - _turret.rounds)
				payload = _warehouse.take(upgrades.type, requested)
				if payload > 0:
					_crate.show()
					_depart(_turret_dock(), Flight.INBOUND)
				else:
					_depart(_dock(), Flight.RETURNING)
		Flight.INBOUND:
			if _advance(delta):
				_turret.start_drone_reload(payload)
				payload = 0
				_crate.hide()
				_depart(_dock(), Flight.RETURNING)
		Flight.RETURNING:
			if _advance(delta):
				flight = Flight.PARKED
				rotation.y = PI
