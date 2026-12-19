class_name AsterAmmoDrone
extends Node3D

signal destroyed(drone: AsterAmmoDrone)

enum Flight { PARKED, OUTBOUND, LOADING, INBOUND, RETURNING }

const CRATE_SCALE := Vector3(0.60, 0.64, 0.68)

var flight := Flight.PARKED
var payload := 0
var flights_completed := 0
var turret: Node3D
var parking_slot: int
var title: String
var hp: float
var max_hp: float
var _game: Node
var _armor_panels: Node3D
var _status_light: MeshInstance3D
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
var _rotors: Array[Node3D] = []
var _crate: MeshInstance3D

func setup(game: Node, index: int, number: int) -> void:
	_game = game
	_supply = game.supply
	upgrades = game.drone_tuning
	_warehouse = game.warehouse
	parking_slot = index
	title = "ЗД-%02d" % number
	max_hp = upgrades.stat(AsterDroneTuning.Path.HP)
	hp = max_hp
	AsterArt.collider(self, Vector3(.94, .48, .83), Vector3.ZERO, AsterArt.TARGET, self, true)
	_altitude = 25.8 + float(index % 8) * 0.31
	var column := float(index % 4) - 1.5
	var row := 0.5 - floorf(index / 4.0)
	_home = AsterTerrain.DRONE_STRIP + Vector3(column * .90, .20, row * .91) * AsterTerrain.AMMO_PAD_SCALE
	_pickup_offset = Vector3(column * .95, 1.92, 1.74 + row * .75)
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
	AsterOperatorSurface.charger(self)
	AsterOperatorSurface.equipment(_crate, true)
	_armor_panels = Node3D.new()
	add_child(_armor_panels)
	for side in [-1.0, 1.0]:
		AsterArt.box(_armor_panels, Vector3(.13, .19, .51), Vector3(side * .24, .01, .01), AsterArt.METAL)
	_status_light = AsterArt.box(self, Vector3(.22, .029, .058), Vector3(0, .085, -.15), AsterArt.CYAN, true)
	upgrades.upgraded.connect(_upgrade)
	upgrades.visual_rank_changed.connect(_show_upgrade)
	for path in range(upgrades.path_count()):
		_show_upgrade(path, upgrades.visual_rank(path))

func _upgrade(path: int, _level: int) -> void:
	if path == AsterDroneTuning.Path.HP and hp > 0.0:
		var previous := max_hp
		max_hp = upgrades.stat(path)
		hp += max_hp - previous

func _show_upgrade(path: int, rank: float) -> void:
	var ratio := rank / AsterTuning.MAX_LEVEL
	match path:
		AsterDroneTuning.Path.PAYLOAD:
			_crate.scale = CRATE_SCALE * lerpf(1.0, 1.58, ratio)
		AsterDroneTuning.Path.SPEED:
			for rotor in _rotors:
				rotor.scale.x = lerpf(1.0, 1.23, ratio)
				rotor.scale.z = rotor.scale.x
		AsterDroneTuning.Path.ARMOR:
			_armor_panels.visible = rank > 0.0
			_armor_panels.scale.y = lerpf(.46, 1.0, ratio)
		AsterDroneTuning.Path.HP:
			_status_light.scale.x = lerpf(.45, 1.0, ratio)

func _dock() -> Vector3:
	return _home

func _turret_dock() -> Vector3:
	if turret is AsterDreadnought:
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
	global_position = global_position.move_toward(point, upgrades.stat(AsterDroneTuning.Path.SPEED) * delta)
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
	if is_instance_valid(turret) and payload > 0:
		_warehouse.return_rounds(turret.tuning.type, payload)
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
	if flight == Flight.PARKED:
		if servicing():
			var rate: float = _game.ammo_fleet.station_tuning.stat(AsterEngineeringTuning.Station.HEAL)
			repair(rate * delta)
		return
	for index in range(_rotors.size()):
		_rotors[index].rotate_y(delta * (17.0 if index % 2 == 0 else -17.0))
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
				var requested := mini(upgrades.payload_for(kind), turret.capacity() - turret.rounds)
				payload = _warehouse.take(kind, requested)
				if payload == 0:
					cancel_delivery()
					return
				_crate.show()
				_game.machine_audio.play_event(self, AsterAudio03Bank.DRONE, &"pickup")
				_depart(_turret_dock(), Flight.INBOUND)
		Flight.INBOUND:
			if _advance(delta):
				if turret.start_drone_reload(payload) > 0:
					flights_completed += 1
					_game.machine_audio.play_event(self, AsterAudio03Bank.DRONE, &"handoff")
				payload = 0
				_crate.hide()
				_release_target()
				_depart(_dock(), Flight.RETURNING)
		Flight.RETURNING:
			if _advance(delta):
				flight = Flight.PARKED
				rotation.y = PI
				_game.machine_audio.play_event(self, AsterAudio03Bank.DRONE, &"dock")
