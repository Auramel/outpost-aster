class_name AsterEngineering
extends Node3D

const Config := preload("res://scripts/fleet_config.gd")
const Models := preload("res://scripts/fleet_models.gd")
const Robot = AsterEngineeringTuning.Robot
const Station = AsterEngineeringTuning.Station
const DOCK := AsterTerrain.ENGINEER_STRIP
const FLIGHT_HEIGHT := 25.8
const FLIGHT_MASK := AsterArt.SOLID | AsterArt.ACCESS
const COLUMN_OFFSETS: Array[Vector3] = [
	Vector3.FORWARD * .66, Vector3.BACK * .66, Vector3.LEFT * .66, Vector3.RIGHT * .66,
	Vector3(.47, 0, .47), Vector3(.47, 0, -.47), Vector3(-.47, 0, .47), Vector3(-.47, 0, -.47),
]
const VERTICAL_APPROACHES: Array[Vector3] = [
	Vector3.ZERO, Vector3.BACK * 2.2, Vector3.BACK * 3.4, Vector3.FORWARD * 2.2,
	Vector3.LEFT * 2.4, Vector3.RIGHT * 2.4, Vector3.BACK * 5.3,
	Vector3(3.9, 0, 3.9), Vector3(-3.9, 0, 3.9),
	Vector3(0, 3.45, -5.3), # Follow the ramp under the inner gatehouse.
]
const STATION_MODULES := [&"turret_cartridge", &"station", &"turret_cartridge"]
const STATION_LOCATIONS := [Vector3(1.69, 0.26, -0.77), Vector3(-1.66, 0.0, -0.79),
	Vector3(1.69, 0.63, -0.78)]
const STATION_SCALES := [Vector3(1.07, 1.18, 1.35), Vector3(0.45, 0.50, 0.50),
	Vector3(1.05, 1.16, 1.21)]

var station_tuning: AsterEngineeringTuning
var robot_tuning: AsterEngineeringTuning
var robots: Array[AsterEngineer] = []
var orders: Array[float] = []
var production_left := 0.0
var _game: Node
var _balance: AsterBalance
var _plan_left := 0.0
var _serial := 0
var _assembly: Node3D
var _depot := Node3D.new()
var _station_modules: Dictionary[int, MeshInstance3D] = {}
var _manual_repair: Dictionary[int, float] = {}
var _repair_credit := 0.0
var _construction_credit := 0.0
var _manual_construction: Dictionary[int, float] = {}

func setup(game: Node) -> void:
	_game = game
	_balance = game.balance
	robot_tuning = AsterEngineeringTuning.new(_balance)
	station_tuning = AsterEngineeringTuning.new(_balance, true)
	_depot.name = "EngineerDock"
	add_child(_depot)
	_depot.position = DOCK
	station_tuning.visual_rank_changed.connect(_show_station_rank)
	_assembly = AsterEngineer.build_model(self)
	_assembly.position = DOCK + Vector3(0, 0.075, -1.77)
	_assembly.hide()
	AsterOperatorSurface.engineer(_assembly)
	Models.bind(_assembly.get_child(0), Models.Kind.KSM, robot_tuning)
	for slot in _balance.engineer_limit:
		Models.berth(self, _parking_spot(slot) - Vector3.UP * .084, 1.29, 1.10)
	for index in range(_balance.engineer_initial_count):
		_spawn()

func _show_station_rank(path: int, level: float) -> void:
	if not _station_modules.has(path):
		_station_modules[path] = AsterModels.attach(_depot, STATION_MODULES[path], STATION_LOCATIONS[path], STATION_SCALES[path], false)
		AsterOperatorSurface.equipment(_station_modules[path])
	var rank := level / station_tuning.level_cap(path)
	_station_modules[path].scale = STATION_SCALES[path] * lerpf(0.27, lerpf(0.76, 1.11, rank), smoothstep(0.0, 1.0, level))

func _spawn() -> void:
	var robot := AsterEngineer.new()
	var occupied := {}
	for active in robots:
		occupied[active.parking_slot] = true
	for slot in range(_balance.engineer_limit):
		if not occupied.has(slot):
			robot.parking_slot = slot
			break
	robot.position = _parking_spot(robot.parking_slot)
	_serial += 1
	add_child(robot)
	robot.setup(_game, robot_tuning, _serial)
	robot.destroyed.connect(_lost_robot)
	robots.append(robot)

func _lost_robot(robot: AsterEngineer) -> void:
	robot.cancel_mine()
	robots.erase(robot)
	_game.notify("%s уничтожен" % robot.title)
	_plan_left = 0.0

func _parking_spot(slot: int) -> Vector3:
	return DOCK + Vector3((float(slot) - float(_balance.engineer_limit - 1) * .5) * Config.ENGINEER_PITCH, .09, 0)

func population() -> int:
	return robots.size() + orders.size()

func complete_for_test() -> void:
	orders.clear()
	production_left = 0.0
	_assembly.hide()
	for robot in robots:
		robot.repair(robot.max_hp)
	for slot in range(robots.size(), _balance.engineer_limit):
		_spawn()
	_plan_left = 0.0

func enqueue(available_funds: int) -> bool:
	if population() >= _balance.engineer_limit or available_funds < station_tuning.stat(Station.PRICE):
		return false
	orders.append(station_tuning.stat(Station.PRODUCTION))
	if orders.size() == 1:
		production_left = orders[0]
		_assembly.scale = Vector3(1.0, 0.15, 1.0)
		_assembly.show()
	return true

func tick(delta: float) -> void:
	if not orders.is_empty():
		production_left = maxf(0.0, production_left - delta)
		_assembly.scale.y = lerpf(0.15, 1.0, 1.0 - production_left / orders[0])
		if production_left <= 0.00001:
			orders.pop_front()
			_spawn()
			_assembly.visible = not orders.is_empty()
			production_left = orders[0] if not orders.is_empty() else 0.0
			_plan_left = 0.0
	_plan_left -= delta
	if _plan_left <= 0.0:
		_plan_left = 0.42
		_update_orders()
	for robot in robots:
		robot.tick(delta)

func _drone(target: Node3D) -> bool:
	return target is AsterEngineer or target is AsterAmmoDrone or (is_instance_valid(_game.recon) and target == _game.recon.flight)

func needs_work(target: Node3D) -> bool:
	if is_instance_valid(target) and _drone(target) and target.sand.down:
		return target.sand.landed
	if not is_instance_valid(target):
		return false
	if target is AsterTurretSite:
		if is_instance_valid(target.dreadnought):
			return target.dreadnought.fault.severity != 0
		return target.building and target.can_build()
	if target is AsterTurret:
		return (target.fault.severity != 0 or target.hp < target.max_hp) and (not target.rebuilding or target._mount_ready())
	if target is AsterStructure:
		return target.hp < target.max_hp and (not target.is_core or target.hp > 0.0)
	return (target is AsterEngineer or target is AsterAmmoDrone) and target.hp > 0 and target.hp < target.max_hp

func work(selected: Node3D, amount: float, manual: bool) -> bool:
	var target := selected
	if selected is AsterTurretSite and is_instance_valid(selected.turret):
		target = selected.turret
	if not needs_work(target):
		return false
	if _drone(target) and target.sand.down:
		return target.sand.service(target, amount)
	if target is AsterTurret and not target.rebuilding and target.fault.severity:
		return target.fault.service(amount)
	if target is AsterTurretSite and is_instance_valid(target.dreadnought):
		return target.dreadnought.fault.service(amount)
	if target is AsterTurretSite:
		var before_build: float = target.progress
		if not target.repair(amount):
			return false
		if manual:
			_pay_for_construction(target, target.progress - before_build)
		return true
	var before: float = target.hp
	if (target is AsterTurret and target.rebuilding) or (target is AsterStructure and target.restoring):
		amount *= _balance.restoration_factor
	if not target.repair(amount):
		return false
	if manual:
		_pay_for_repair(target, target.hp - before)
	return true

static func area_anchor(selected: Node) -> Node3D:
	var target: Node = selected.turret if selected is AsterTurretSite else selected
	if target is AsterStructure and not target.restoring and target.hp > 0.0:
		return target
	if target is AsterTurret and not target.rebuilding and target.hp > 0.0:
		return target
	return null

func work_nearby(selected: Node3D, center: Vector3, source: Vector3, reach: float, radius: float, amount: float, contacts: Array[Vector3]) -> Node3D:
	var primary := area_anchor(selected)
	if primary == null or _balance.area_repair_secondary_limit <= 0:
		return null
	var spots: Dictionary[Node3D, Vector3] = {}
	for target: Node3D in _game.recovery_targets():
		if target == primary:
			continue
		var spot: Vector3 = target.closest_point(source)
		if spot.distance_squared_to(center) <= radius * radius and spot.distance_squared_to(source) <= reach * reach:
			spots[target] = spot
	var targets := spots.keys()
	targets.sort_custom(func(left: Node3D, right: Node3D) -> bool:
		return spots[left].distance_squared_to(center) < spots[right].distance_squared_to(center))
	var first_repaired: Node3D
	for target in targets:
		var spot := _visible_contact(target, spots[target], source, center, reach, radius)
		if not spot.is_finite():
			continue
		if work(target, amount * _balance.area_repair_fraction, true):
			if first_repaired == null:
				first_repaired = target
			contacts.append(spot)
			if contacts.size() == _balance.area_repair_secondary_limit:
				break
	return first_repaired

func _visible_contact(target: Node3D, nearest: Vector3, source: Vector3, center: Vector3, reach: float, radius: float) -> Vector3:
	var samples: Array[Vector3] = [nearest]
	if target is AsterStructure:
		# A gatepost can screen the shared edge while the middle of the next panel is visible.
		var local := target.to_local(nearest)
		local.x = 0.0
		var face := target.to_global(local)
		samples.append(nearest.lerp(face, 0.45))
		samples.append(face)
	for point in samples:
		if point.distance_squared_to(source) > reach * reach or point.distance_squared_to(center) > radius * radius:
			continue
		var hit := AsterArt.ray(get_world_3d(), source, point, AsterArt.SOLID | AsterArt.ACCESS)
		if hit.is_empty() or AsterArt.hit_target(hit.collider) == target:
			return point
	return Vector3.INF

func _pay_for_construction(site: AsterTurretSite, built: float) -> void:
	var id := site.get_instance_id()
	var previous: float = _manual_construction.get(id, 0.0)
	var credit := clampf(built, 0.0, 1.0 - previous)
	_manual_construction[id] = previous + credit
	_construction_credit += credit * _balance.manual_construction_points
	var reward := floori(_construction_credit + 0.00001)
	_construction_credit -= reward
	_game.combat_points += reward

func _pay_for_repair(target: Node3D, restored: float) -> void:
	var id := target.get_instance_id()
	if (target is AsterEngineer or target is AsterAmmoDrone) and not _manual_repair.has(id):
		target.connect(&"destroyed", _forget_repair, CONNECT_ONE_SHOT)
	var previous: float = _manual_repair.get(id, 0.0)
	var credit := clampf(restored, 0.0, target.max_hp - previous)
	_manual_repair[id] = previous + credit
	_repair_credit += credit
	var reward := floori(_repair_credit / _balance.repair_hp_per_point)
	if reward > 0:
		_repair_credit -= reward * _balance.repair_hp_per_point
		_game.combat_points += reward

func _forget_repair(target: Node3D) -> void:
	_manual_repair.erase(target.get_instance_id())

func _update_orders() -> void:
	if robots.is_empty():
		return
	var worksite: Array[Node3D] = []
	for vehicle: Node3D in _game.ammo_fleet.drones:
		if vehicle.sand.down and vehicle.sand.landed:
			worksite.append(vehicle)
	if is_instance_valid(_game.recon) and _game.recon.flight.sand.down and _game.recon.flight.sand.landed:
		worksite.append(_game.recon.flight)
	for battery: AsterTurretSite in _game.turret_sites:
		if is_instance_valid(battery.dreadnought) and battery.dreadnought.fault.severity:
			worksite.append(battery)
	for target: Node3D in _game.active_sites + _game.walls + _game.turrets + [_game.core] + robots:
		if needs_work(target):
			worksite.append(target)
	var foundations := {}
	for site: AsterTurretSite in _game.active_sites:
		if not site.can_build():
			foundations[site.wall] = true
	for turret: AsterTurret in _game.turrets:
		if turret.rebuilding and not turret._mount_ready():
			foundations[turret.wall] = true
	var priorities: Dictionary[Node3D, float] = {}
	var points: Dictionary[Node3D, Vector3] = {}
	for target in worksite:
		priorities[target] = _priority(target, foundations.has(target))
		points[target] = _service_point(target)
	var assigned := {}
	for robot in robots:
		if robot.mining_suspended:
			continue
		var blocked: Array[Node3D] = []
		while true:
			var best: Node3D
			var score := -INF
			for target in worksite:
				if assigned.has(target) and (_drone(target) or (target is AsterTurret and target.fault.severity) or (target is AsterTurretSite and is_instance_valid(target.dreadnought))):
					continue
				if target == robot or target in blocked:
					continue
				var distance := robot.global_position.distance_to(points[target])
				var count: int = assigned.get(target, 0)
				var rating := priorities[target] - distance * 0.22 - float(count) * 6.0
				if target == robot.assignment:
					rating += 1.0
				if rating > score:
					best = target
					score = rating
			if best == null:
				if robot.hp < robot.max_hp or not _dispatch_mine(robot):
					robot.cancel_mine()
					_return_to_station(robot)
				break
			if _assign(robot, best, points[best]):
				assigned[best] = int(assigned.get(best, 0)) + 1
				break
			# Retry this job next dispatch without stranding the crew at the previous repair.
			blocked.append(best)

func _dispatch_mine(robot: AsterEngineer) -> bool:
	if robot.mine_slot >= 0:
		if not robot.needs_route():
			return true
		robot.cancel_mine()
		return false
	if _game.support.pending.is_empty():
		return false
	var slot: int = _game.support.claim(robot)
	if slot < 0:
		return false
	var dock := _parking_spot(robot.parking_slot) + Vector3.UP * .5
	var route := _path(robot.global_position, dock)
	if route.is_empty():
		_game.support.release(slot, robot.number)
		return false
	robot.set_task(null, false, route)
	robot.mine_slot = slot
	return true

func _assign(robot: AsterEngineer, target: Node3D, point: Vector3) -> bool:
	if target == robot.assignment and not robot.needs_route():
		if robot.is_traveling() or in_work_range(robot, target):
			return true
	var spread := Vector3.RIGHT * (float(robot.number % 3) - 1.0) * 0.40
	var route := _path(robot.global_position, point + spread, not robot.needs_route())
	if route.is_empty() and not in_work_range(robot, target):
		return false
	robot.set_task(target, false, route)
	return true

func _return_to_station(robot: AsterEngineer) -> void:
	var service := robot.hp < robot.max_hp
	var park := _parking_spot(robot.parking_slot)
	if robot.assignment == null and service == robot.servicing and not robot.needs_route():
		if robot.is_traveling() or robot.global_position.distance_squared_to(park) <= .0025:
			return
	robot.set_task(null, service, _path(robot.global_position, park, not robot.needs_route()))

func _priority(target: Node3D, foundation: bool) -> float:
	if target is AsterTurretSite:
		return 90.0
	if _drone(target) and target.sand.down:
		return 78.
	var missing: float = 1.0 - target.hp / target.max_hp
	if target is AsterStructure:
		if target.is_core:
			return (108.0 if target.hp < target.max_hp * 0.32 else 16.0) + missing * 9.0
		if foundation:
			return 76.0 + missing * 9.0
		return (24.0 if target.is_gate else 52.0) + missing * 9.0
	if target is AsterTurret:
		return 38.0 + missing * 9.0
	return 10.0 + missing * 9.0

func _service_point(target: Node3D) -> Vector3:
	if target is AsterTurretSite or target is AsterTurret:
		var mount: AsterTurretSite = target if target is AsterTurretSite else target.site
		var toward_yard := Vector3.FORWARD
		if is_instance_valid(mount.wall) and mount.wall.is_outwork:
			return mount.global_position + Vector3(0, 1.04, .48)
		elif mount.type == AsterTurretTuning.Type.DRAGONFLY:
			toward_yard = Vector3.LEFT * signf(mount.global_position.x)
		return mount.global_position + toward_yard * 1.42 + Vector3.UP * .50
	if target is AsterStructure:
		if target.is_core:
			return target.global_position + Vector3(0, 1.10, 1.12)
		if target.is_outwork:
			return target.global_position + Vector3(0, 1.48, 1.62)
		if target.is_gate:
			return target.global_position + Vector3(0, 1.50, -1.62)
		# Stay above the sloping deck even before the missing wall reappears.
		return target.global_position + Vector3(0, target.authored_bounds.end.y + .90, -4.80)
	return target.global_position + Vector3(1.05, .12, .72)

func in_work_range(robot: AsterEngineer, target: Node3D) -> bool:
	var origin := robot.attack_position()
	var point := work_contact(robot, target)
	if origin.distance_squared_to(point) > 5.3:
		return false
	var hit := AsterArt.ray(get_world_3d(), origin, point, AsterArt.SOLID)
	return hit.is_empty() or AsterArt.hit_target(hit.collider) == target

func work_contact(robot: AsterEngineer, target: Node3D) -> Vector3:
	if target is AsterTurret or target is AsterTurretSite:
		return target.attack_position()
	return target.closest_point(robot.attack_position())

func _path(from: Vector3, to: Vector3, allow_direct := true) -> PackedVector3Array:
	# A direct approach under a roof can leave the robot without an exit after repair.
	var approach := flight_column(to)
	if not approach.is_finite():
		return PackedVector3Array()
	if allow_direct and _clear_flight(from, to):
		return PackedVector3Array([to])
	var takeoff := flight_column(from)
	if not takeoff.is_finite():
		return PackedVector3Array()
	var altitude := maxf(FLIGHT_HEIGHT, maxf(takeoff.y, approach.y) + .40)
	var crest := Vector3(takeoff.x, altitude, takeoff.z)
	var descent := Vector3(approach.x, altitude, approach.z)
	if not _clear_flight(crest, descent):
		return PackedVector3Array()
	return PackedVector3Array([takeoff, crest, descent, approach, to])

func flight_column(at: Vector3) -> Vector3:
	for offset in VERTICAL_APPROACHES:
		var step := at + offset
		var top := Vector3(step.x, maxf(FLIGHT_HEIGHT, step.y + .4), step.z)
		if (offset.is_zero_approx() or _clear_flight(at, step)) and _clear_flight(step, top):
			return step
	return Vector3.INF

func _clear_flight(from: Vector3, to: Vector3) -> bool:
	if from.distance_squared_to(to) < .0225:
		return true
	var heading := AsterArt.horizontal(to - from).normalized()
	var edge := Vector3.RIGHT if heading.is_zero_approx() else heading.cross(Vector3.UP)
	var world := get_world_3d()
	if heading.is_zero_approx():
		# A rotated corner can clip the edge of a gallery between the axial rays.
		for offset in COLUMN_OFFSETS:
			if not AsterArt.ray(world, from + offset, to + offset, FLIGHT_MASK).is_empty():
				return false
	for offset: Vector3 in [Vector3.UP * .34, Vector3.UP * .64, Vector3.UP * .34 + edge * .41,
			Vector3.UP * .34 - edge * .41, Vector3.UP * .18]:
		if not AsterArt.ray(world, from + offset, to + offset, FLIGHT_MASK).is_empty():
			return false
	return true
