class_name AsterDreadnoughtBattery
extends RefCounted

const Support = AsterTurretTuning.SupportPath
const Type = AsterTurretTuning.Type
const TARGET_REFRESH := 0.24

var cooldown := 0.0
var active := false
var rounds_left := 0
var last_burst: PackedVector3Array
var _game: Node
var _guns: Array[AsterDreadnought]
var _series_guns: Array[AsterDreadnought] = []
var _balance: AsterBalance
var _tuning: AsterTurretTuning
var _warehouse: AsterSupply
var _assigned: Array[AsterBug] = []
var _targeting_left := 0.0
var _delay := 0.0
var _replan := 0.0
var _time := 0.0

func setup(game: Node, guns: Array[AsterDreadnought]) -> void:
	_game = game
	_guns = guns
	_balance = game.balance
	_tuning = game.turret_tunings[Type.DREADNOUGHT]
	_warehouse = game.warehouse

func salvos() -> int:
	return roundi(_tuning.stat(Support.SALVOS))

func shells() -> int:
	return salvos() * _guns.size() * AsterDreadnought.BARRELS

func detection_range() -> float:
	return _game.daylight.turret_detection_range(_tuning.stat(Support.RANGE))

func can_engage() -> bool:
	return not active and cooldown <= 0.0 and not _guns.is_empty() \
		and _warehouse.stock(AsterSupply.Ammo.DREADNOUGHT) >= shells()

func status() -> String:
	if active:
		return "Серия залпов"
	if _guns.is_empty():
		return "Т-5 не установлены"
	if cooldown > 0.0:
		return "Перезарядка"
	if _warehouse.stock(AsterSupply.Ammo.DREADNOUGHT) < shells():
		return "Недостаточно снарядов"
	return "Ожидание целей"

func tick(delta: float, enemies: Array[AsterBug]) -> void:
	cooldown = maxf(0.0, cooldown - delta)
	_time += delta
	var alert := 0.60 + 0.40 * sin(_time * 15.0) if active else 0.0
	for gun: AsterDreadnought in _guns:
		if is_instance_valid(gun):
			gun.tick(delta, alert if gun in _series_guns else 0.0)
	if active:
		_advance_series(delta, enemies)
	elif can_engage():
		_seek_target(delta, enemies)

func _seek_target(delta: float, enemies: Array[AsterBug]) -> void:
	_replan -= delta
	if _replan > 0.0:
		return
	_replan = TARGET_REFRESH
	# Give the series a fixed crew and ammunition budget. New guns join the next one.
	for gun: AsterDreadnought in _guns:
		if is_instance_valid(gun):
			_series_guns.append(gun)
	_assigned.resize(_series_guns.size())
	_assign(enemies)
	var has_target := _assigned.any(func(target: AsterBug) -> bool: return target != null)
	var series_shells := salvos() * _series_guns.size() * AsterDreadnought.BARRELS
	if not has_target or not _warehouse.hold_barrage(series_shells):
		_clear_assignments()
		return
	active = true
	rounds_left = salvos()
	last_burst.clear()
	_delay = _balance.barrage_warning
	_targeting_left = _delay + _balance.barrage_target_timeout
	_time = 0.0

func _advance_series(delta: float, enemies: Array[AsterBug]) -> void:
	_delay = maxf(0.0, _delay - delta)
	if rounds_left <= 0:
		if _delay <= 0.0:
			_finish()
		return
	_targeting_left -= delta
	_replan -= delta
	if _replan <= 0.0:
		_replan = TARGET_REFRESH
		_assign(enemies)
	if _delay > 0.0:
		return
	var ready: Array[AsterDreadnought] = []
	var assigned_count := 0
	for index in range(_series_guns.size()):
		var target := _assigned[index]
		var gun := _series_guns[index]
		if not is_instance_valid(gun) or not is_instance_valid(target) or not _ground_target(target) \
				or not gun.in_detection_range(target.hit_point()):
			continue
		assigned_count += 1
		if gun.aligned() and gun.can_hit(gun.aim_point) and (_heavy_target(target) or _group_still_dense(gun.aim_point, enemies)):
			ready.append(gun)
	if _targeting_left > 0.0 and (ready.is_empty() or ready.size() < assigned_count):
		return
	if ready.is_empty():
		_finish()
		return
	_burst(ready)

func _burst(ready: Array[AsterDreadnought]) -> void:
	var first := last_burst.is_empty()
	last_burst.clear()
	var impact := 0.0
	var firing_origin := Vector3.ZERO
	for gun in ready:
		last_burst.append(gun.aim_point)
		gun.fire_salvo()
		firing_origin += gun.global_position
		_warehouse.fire_reserved_shells(AsterDreadnought.BARRELS)
		impact = maxf(impact, gun.effect_strength(_game.player.global_position))
	_game.turret_audio.play_shot(Type.DREADNOUGHT, _game, firing_origin / last_burst.size())
	if first:
		_game.notify("Дредноуты · батарея ведёт огонь")
	_game.player.barrage_jolt(impact)
	rounds_left -= 1
	_delay = _balance.barrage_interval if rounds_left > 0 else _balance.barrage_last_impact_delay
	_targeting_left = _delay + _balance.barrage_target_timeout

func _finish() -> void:
	active = false
	rounds_left = 0
	_warehouse.release_barrage()
	_clear_assignments()
	if not last_burst.is_empty():
		cooldown = _balance.barrage_cooldown
		_replan = 0.0
		_game.notify("Дредноуты · батарея на перезарядке")

func _clear_assignments() -> void:
	_assigned.clear()
	for gun: AsterDreadnought in _series_guns:
		if is_instance_valid(gun):
			gun.aim_point = Vector3.INF
	_series_guns.clear()

func _any_in_range(points: PackedVector3Array) -> bool:
	for gun in _series_guns:
		if not is_instance_valid(gun):
			continue
		var origin := gun.global_position
		var reach := gun.detection_range()
		var limit := reach * reach
		for point in points:
			if origin.distance_squared_to(point) <= limit:
				return true
	return false

func _assign(enemies: Array[AsterBug]) -> void:
	var positions := PackedVector3Array()
	var candidates: Array[AsterBug] = []
	for enemy in enemies:
		if _ground_target(enemy):
			candidates.append(enemy)
			positions.append(enemy.hit_point())
	# A target must be in range at its actual position as well as at the
	# predicted impact. Once one is in range, all neighbours still count.
	if not _any_in_range(positions):
		_assigned.fill(null)
		for gun in _series_guns:
			if is_instance_valid(gun):
				gun.aim_point = Vector3.INF
		return
	for index in range(positions.size()):
		var enemy := candidates[index]
		var point := positions[index]
		var lead := minf(1.12, point.z / AsterBallistics.TURRET_SPEED)
		var predicted := point + enemy.velocity * lead
		var ground_offset := point.y - AsterTerrain.surface_height(point.x, point.z)
		predicted.y = AsterTerrain.surface_height(predicted.x, predicted.z) + clampf(ground_offset, 0.40, 1.8)
		positions[index] = predicted
	var radius := _tuning.stat(Support.BLAST_RADIUS)
	var radius_squared := radius * radius
	var densities := PackedInt32Array()
	densities.resize(positions.size())
	densities.fill(1)
	for index in range(positions.size()):
		var point := positions[index]
		for neighbor in range(index + 1, positions.size()):
			if point.distance_squared_to(positions[neighbor]) < radius_squared:
				densities[index] += 1
				densities[neighbor] += 1
	var claimed := PackedVector3Array()
	for index in range(_series_guns.size()):
		var gun := _series_guns[index]
		if not is_instance_valid(gun):
			_assigned[index] = null
			continue
		var best := _choose_position(gun, candidates, positions, densities, claimed, radius)
		_assigned[index] = candidates[best] if best >= 0 else null
		gun.aim_point = positions[best] if best >= 0 else Vector3.INF
		if best >= 0:
			claimed.append(positions[best])

func _choose_position(gun: AsterDreadnought, candidates: Array[AsterBug], positions: PackedVector3Array,
		densities: PackedInt32Array, claimed: PackedVector3Array, radius: float) -> int:
	var best := -1
	var best_priority := -1
	var best_score := -INF
	var spread := radius * 1.7
	var inner := radius * 0.40
	for index in range(positions.size()):
		var target := candidates[index]
		var heavy := _heavy_target(target)
		if not heavy and densities[index] < _balance.barrage_group_minimum:
			continue
		var point := positions[index]
		var priority := int(heavy)
		var score := densities[index] - point.distance_to(gun.global_position) * 0.014
		for previous in claimed:
			score -= 5.0 * (1.0 - smoothstep(inner, spread, point.distance_to(previous)))
		if (priority > best_priority or (priority == best_priority and score > best_score)) \
				and gun.in_detection_range(target.hit_point()) and gun.can_hit(point) \
				and (heavy or _group_still_dense(point, candidates, true)):
			best_priority = priority
			best_score = score
			best = index
	return best

func _group_still_dense(point: Vector3, enemies: Array[AsterBug], prefiltered := false) -> bool:
	var radius := _tuning.stat(Support.BLAST_RADIUS)
	var radius_squared := radius * radius
	var world: World3D = _game.get_world_3d()
	var origin := point + Vector3.UP * 0.08
	var count := 0
	for enemy in enemies:
		if not prefiltered and not _ground_target(enemy):
			continue
		var contact := enemy.hit_point()
		if point.distance_squared_to(contact) >= radius_squared or not AsterArt.ray(world, origin, contact, AsterArt.SOLID).is_empty():
			continue
		count += 1
		if count >= _balance.barrage_group_minimum:
			return true
	return false

static func _ground_target(enemy: AsterBug) -> bool:
	return is_instance_valid(enemy) and enemy.hp > 0.0 and not enemy.is_airborne() \
		and enemy.state not in [&"incoming", &"carried", &"transport_fall"] \
		and enemy.hit_point().z > AsterTerrain.FRONT_APPROACH_Z + 7.0

static func _heavy_target(enemy: AsterBug) -> bool:
	return enemy.kind in [AsterBug.Kind.TANK, AsterBug.Kind.SUPER_TANK]
