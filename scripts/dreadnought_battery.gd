class_name AsterDreadnoughtBattery
extends RefCounted

const Support = AsterTurretTuning.SupportPath
const TARGET_REFRESH := 0.24

var cooldown := 0.0
var active := false
var rounds_left := 0
var last_burst: PackedVector3Array
var _game: Node
var _guns: Array[AsterDreadnought]
var _balance: AsterBalance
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
	_warehouse = game.warehouse
	_assigned.resize(guns.size())

func salvos() -> int:
	return roundi(_guns[0].tuning.stat(Support.SALVOS))

func shells() -> int:
	return salvos() * _guns.size() * AsterDreadnought.BARRELS

func can_start(funds: int) -> bool:
	return not active and cooldown <= 0.0 and funds >= _balance.barrage_price and _warehouse.stock(AsterSupply.Ammo.DREADNOUGHT) >= shells()

func start(funds: int) -> bool:
	if not can_start(funds) or not _warehouse.hold_barrage(shells()):
		return false
	active = true
	rounds_left = salvos()
	last_burst.clear()
	_delay = _balance.barrage_warning
	_targeting_left = _delay + _balance.barrage_target_timeout
	_replan = 0.0
	_time = 0.0
	_game.sound.announce(&"barrage")
	_game.sound.emit_event(&"siren", _game.gate.global_position + Vector3.UP * 4.0, 0.88)
	return true

func tick(delta: float, enemies: Array[AsterBug]) -> void:
	cooldown = maxf(0.0, cooldown - delta)
	_time += delta
	var alert := 0.60 + 0.40 * sin(_time * 15.0) if active else 0.0
	for gun in _guns:
		gun.tick(delta, alert)
	if not active:
		return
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
	var ready: Array[int] = []
	var assigned_count := 0
	for index in range(_guns.size()):
		var target := _assigned[index]
		if not is_instance_valid(target) or target.hp <= 0.0 or not _guns[index].in_detection_range(target.hit_point()):
			continue
		assigned_count += 1
		if _guns[index].aligned():
			ready.append(index)
	if ready.is_empty() or ready.size() != assigned_count or assigned_count != _guns.size():
		if _targeting_left > 0.0:
			return
	if ready.is_empty():
		_finish()
		return
	_burst(ready)

func _burst(ready: Array[int]) -> void:
	var first := last_burst.is_empty()
	last_burst.clear()
	var impact := 0.0
	var center := Vector3.ZERO
	for index in ready:
		var target := _assigned[index]
		var gun := _guns[index]
		if target.hp <= 0.0 or not gun.in_detection_range(target.hit_point()) or not gun.can_hit(gun.aim_point):
			continue
		last_burst.append(gun.aim_point)
		center += gun.global_position
		_game.audio_contact(target.kind)
		gun.fire_salvo()
		_warehouse.fire_reserved_shells(AsterDreadnought.BARRELS)
		impact = maxf(impact, gun.effect_strength(_game.player.global_position))
	if last_burst.is_empty():
		_finish()
		return
	if first:
		_game.notify("Дредноуты · батарея ведёт огонь")
	_game.player.barrage_jolt(impact)
	_game.sound.barrage_pulse(center / last_burst.size(), last_burst.size(), impact)
	rounds_left -= 1
	_delay = _balance.barrage_interval if rounds_left > 0 else _balance.barrage_last_impact_delay
	_targeting_left = _delay + _balance.barrage_target_timeout

func _finish() -> void:
	active = false
	rounds_left = 0
	cooldown = _balance.barrage_cooldown
	_warehouse.release_barrage()
	_assigned.fill(null)
	for gun in _guns:
		gun.aim_point = Vector3.INF
	_game.notify("Дредноуты · батарея на перезарядке")

func _assign(enemies: Array[AsterBug]) -> void:
	var positions := PackedVector3Array()
	var candidates: Array[AsterBug] = []
	for enemy in enemies:
		if enemy.hp <= 0.0 or enemy.is_airborne():
			continue
		var point := enemy.hit_point()
		if point.z <= AsterTerrain.FRONT_APPROACH_Z + 7.0:
			continue
		var lead := minf(1.12, point.z / AsterBallistics.TURRET_SPEED)
		var predicted := point + enemy.velocity * lead
		var ground_offset := point.y - AsterTerrain.surface_height(point.x, point.z)
		predicted.y = AsterTerrain.surface_height(predicted.x, predicted.z) + clampf(ground_offset, 0.40, 1.8)
		positions.append(predicted)
		candidates.append(enemy)
	var radius := _guns[0].tuning.stat(Support.BLAST_RADIUS)
	var radius_squared := radius * radius
	var densities := PackedFloat32Array()
	densities.resize(positions.size())
	densities.fill(1.0)
	for index in range(positions.size()):
		var point := positions[index]
		for neighbor in range(index + 1, positions.size()):
			if point.distance_squared_to(positions[neighbor]) < radius_squared:
				densities[index] += 1.0
				densities[neighbor] += 1.0
	var claimed := PackedVector3Array()
	for gun_index in range(_guns.size()):
		var gun := _guns[gun_index]
		var best := _choose_position(gun, candidates, positions, densities, claimed, radius)
		_assigned[gun_index] = candidates[best] if best >= 0 else null
		gun.aim_point = positions[best] if best >= 0 else Vector3.INF
		if best >= 0:
			claimed.append(positions[best])

func _choose_position(gun: AsterDreadnought, candidates: Array[AsterBug], positions: PackedVector3Array, densities: PackedFloat32Array, claimed: PackedVector3Array, radius: float) -> int:
	var best := -1
	var best_score := -INF
	var spread := radius * 1.7
	var inner := radius * 0.40
	for index in range(positions.size()):
		var point := positions[index]
		var score := densities[index] - point.distance_to(gun.global_position) * 0.014
		for previous in claimed:
			score -= 5.0 * (1.0 - smoothstep(inner, spread, point.distance_to(previous)))
		if score > best_score and gun.in_detection_range(candidates[index].hit_point()) and gun.can_hit(point):
			best_score = score
			best = index
	return best
