class_name AsterDreadnoughtBattery
extends RefCounted

const Support = AsterTurretTuning.SupportPath
const Type = AsterTurretTuning.Type
const TARGET_REFRESH := 0.24
enum Priority { NONE, HEAVY, GROUP, HEAVY_GROUP, SUPER_TANK }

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
	# Revalidate the live group on the very tick of the shot, including
	# during a long alignment. Never keep a stale centre after dispersion.
	var due := _delay <= 0.0
	if _replan > 0.0 and (not due or (_targeting_left > 0.0 and not _aligned())):
		return
	_replan = TARGET_REFRESH
	_assign(enemies)
	if not _assigned.any(func(target: AsterBug) -> bool: return target != null):
		_finish()
		return
	if not due:
		return
	var ready: Array[AsterDreadnought] = []
	for index in range(_series_guns.size()):
		if _assigned[index] == null:
			continue
		var gun := _series_guns[index]
		if gun.aligned():
			ready.append(gun)
		elif _targeting_left > 0.0:
			return
	if ready.is_empty():
		_finish()
		return
	_burst(ready)

func _aligned() -> bool:
	for index in range(_series_guns.size()):
		var gun := _series_guns[index]
		if is_instance_valid(gun) and is_instance_valid(_assigned[index]) and not gun.aligned():
			return false
	return true

func _burst(ready: Array[AsterDreadnought]) -> void:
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
		cooldown = _tuning.stat(Support.RELOAD)
		_replan = 0.0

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
	var radius := _tuning.stat(Support.BLAST_RADIUS)
	# Cave routes start far outside the battery's reach. Keep the extra radius
	# so neighbours of a target at the edge can still form a group.
	var far_limit := -INF
	for gun in _series_guns:
		if is_instance_valid(gun):
			far_limit = maxf(far_limit, gun.global_position.z + gun.detection_range() + radius)
	for enemy in enemies:
		if _ground_target(enemy) and enemy.hit_point().z <= far_limit:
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
	var contacts := positions.duplicate()
	var heavies := PackedVector3Array()
	for index in range(positions.size()):
		var enemy := candidates[index]
		var point := positions[index]
		var lead := minf(1.12, point.z / AsterBallistics.TURRET_SPEED)
		var predicted := point + enemy.velocity * lead
		var ground := AsterTerrain.surface_height(point.x, point.z)
		var destination := ground if predicted.x == point.x and predicted.z == point.z else AsterTerrain.surface_height(predicted.x, predicted.z)
		predicted.y = destination + clampf(point.y - ground, 0.40, 1.8)
		positions[index] = predicted
		if enemy.is_heavy():
			heavies.append(predicted)
	var densities := AsterAssault.cluster_sizes(positions, radius * radius)
	var claimed := PackedVector3Array()
	for index in range(_series_guns.size()):
		var gun := _series_guns[index]
		if not is_instance_valid(gun):
			_assigned[index] = null
			continue
		var best := _choose_position(gun, candidates, contacts, positions, densities, heavies, claimed, radius)
		_assigned[index] = candidates[best] if best >= 0 else null
		gun.aim_point = positions[best] if best >= 0 else Vector3.INF
		if best >= 0:
			claimed.append(positions[best])

func _priority(target: AsterBug, total: int, heavy: int) -> Priority:
	if target.kind == AsterBug.Kind.SUPER_TANK:
		return Priority.SUPER_TANK
	if total >= _balance.barrage_group_minimum:
		return Priority.HEAVY_GROUP if heavy >= _balance.barrage_heavy_minimum else Priority.GROUP
	return Priority.HEAVY if target.is_heavy() else Priority.NONE

func _choose_position(gun: AsterDreadnought, candidates: Array[AsterBug], contacts: PackedVector3Array,
		positions: PackedVector3Array, densities: PackedInt32Array, heavies: PackedVector3Array,
		claimed: PackedVector3Array, radius: float) -> int:
	var best := -1
	var best_priority := -Vector4.INF
	var spread := radius * 1.7
	var inner := radius * 0.40
	var radius_squared := radius * radius
	var ordered: Array[Vector4] = []
	for index in range(positions.size()):
		var target := candidates[index]
		var point := positions[index]
		var total := densities[index]
		var heavy := 0
		if total >= _balance.barrage_group_minimum and heavies.size() >= _balance.barrage_heavy_minimum:
			for contact in heavies:
				if point.distance_squared_to(contact) < radius_squared:
					heavy += 1
					if heavy == _balance.barrage_heavy_minimum:
						break
		var category := _priority(target, total, heavy)
		if category == Priority.NONE:
			continue
		var overlap := 0.0
		for previous in claimed:
			overlap += _balance.barrage_overlap_penalty * (1.0 - smoothstep(inner, spread, point.distance_to(previous)))
		# A lone heavy keeps the original armour tie-break even next to one light escort.
		var density := total if category != Priority.HEAVY else 1
		ordered.append(Vector4(-category, overlap - density, contacts[index].distance_squared_to(gun.global_position), index))
	ordered.sort()
	for candidate in ordered:
		if -candidate.x < best_priority.x or (-candidate.x == best_priority.x and -candidate.y < best_priority.y):
			break
		var index := int(candidate.w)
		var target := candidates[index]
		var score := Vector4(-candidate.x, -candidate.y, target.body_armor(), -candidate.z)
		if score <= best_priority or not gun.in_detection_range(contacts[index]) or not gun.can_hit(positions[index]):
			continue
		# Density is an upper bound until screened or diverging neighbours
		# are removed. Only cast rays for a candidate that can still win.
		if densities[index] >= _balance.barrage_group_minimum:
			var group := _visible_group(index, candidates, contacts, positions, radius_squared)
			var category := _priority(target, group.x, group.y)
			if category == Priority.NONE:
				continue
			score.x = category
			score.y -= densities[index] - (group.x if category != Priority.HEAVY else 1)
		if score > best_priority:
			best_priority = score
			best = index
	return best

func _visible_group(index: int, candidates: Array[AsterBug], contacts: PackedVector3Array,
		positions: PackedVector3Array, radius_squared: float) -> Vector2i:
	var world: World3D = _game.get_world_3d()
	var point := positions[index]
	var origin := point + Vector3.UP * 0.08
	var counts := Vector2i(1, int(candidates[index].is_heavy()))
	for neighbor in range(positions.size()):
		if neighbor == index or point.distance_squared_to(positions[neighbor]) >= radius_squared \
				or contacts[index].distance_squared_to(contacts[neighbor]) >= radius_squared:
			continue
		if AsterArt.ray(world, origin, positions[neighbor], AsterArt.SOLID).is_empty():
			counts.x += 1
			counts.y += int(candidates[neighbor].is_heavy())
	return counts

static func _ground_target(enemy: AsterBug) -> bool:
	return is_instance_valid(enemy) and enemy.is_rocket_target() \
		and enemy.hit_point().z > AsterTerrain.FRONT_APPROACH_Z + 7.0
