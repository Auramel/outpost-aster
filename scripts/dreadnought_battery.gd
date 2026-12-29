class_name AsterDreadnoughtBattery
extends RefCounted

const Support = AsterTurretTuning.SupportPath
const Type = AsterTurretTuning.Type
const TARGET_REFRESH := 0.24
const MIN_TARGET_Z := AsterTerrain.FRONT_APPROACH_Z + 7.0
enum Priority { NONE, HEAVY, GROUP, HEAVY_GROUP, SUPER_TANK }

var _game: Node
var _guns: Array[AsterDreadnought]
var _balance: AsterBalance
var _tuning: AsterTurretTuning
var _assigned: Array[AsterBug] = []
var _replan := 0.0
var _time := 0.0

func setup(game: Node, guns: Array[AsterDreadnought]) -> void:
	_game = game
	_guns = guns
	_balance = game.balance
	_tuning = game.turret_tunings[Type.DREADNOUGHT]

func detection_range() -> float:
	return _game.daylight.turret_detection_range(_tuning.stat(Support.RANGE))

func can_engage() -> bool:
	for gun in _guns:
		if gun.ready_to_fire():
			return true
	return false

func tick(delta: float, enemies: Array[AsterBug]) -> void:
	_time += delta
	_replan -= delta
	var tracking := false
	var due := false
	for gun in _guns:
		var alert := 0.60 + 0.40 * sin(_time * 15.0) if gun.aim_point.is_finite() else 0.0
		gun.tick(delta, alert)
		if gun.can_track():
			tracking = true
			if gun.ready_to_fire() and gun.aligned():
				due = true
		else:
			gun.aim_point = Vector3.INF
	if not tracking or (not due and _replan > 0.0):
		return
	# Revalidate the group on the firing tick, even between scheduled scans.
	_replan = TARGET_REFRESH
	_assign(enemies)
	for index in range(_guns.size()):
		var gun := _guns[index]
		if gun.ready_to_fire() and gun.aligned():
			gun.fire()
			_assigned[index] = null

func _any_in_range(points: PackedVector3Array) -> bool:
	for gun in _guns:
		if not gun.can_track():
			continue
		var origin := gun.global_position
		var reach := gun.detection_range()
		var limit := reach * reach
		for point in points:
			if origin.distance_squared_to(point) <= limit:
				return true
	return false

func _assign(enemies: Array[AsterBug]) -> void:
	_assigned.resize(_guns.size())
	var positions := PackedVector3Array()
	var velocities := PackedVector3Array()
	var candidates: Array[AsterBug] = []
	var radius := _tuning.stat(Support.BLAST_RADIUS)
	# Cave routes start far outside the battery's reach. Keep the extra radius
	# so neighbours of a target at the edge can still form a group.
	var far_limit := -INF
	for gun in _guns:
		if gun.can_track():
			far_limit = maxf(far_limit, gun.global_position.z + gun.detection_range() + radius)
	for enemy in enemies:
		if _ground_target(enemy) and enemy.hit_point().z <= far_limit:
			candidates.append(enemy)
			positions.append(enemy.hit_point())
			velocities.append(enemy.velocity)
	var trial: Node = _game.assault.battle_trial
	if trial != null and trial.full_native:
		# Native Rippers have no node. Keep only the current scan, including
		# on the firing tick, so deaths cannot leave a target in the battery.
		var batch: Array = trial.pool.artillery(MIN_TARGET_Z, far_limit)
		positions.append_array(batch[0])
		velocities.append_array(batch[1])
		candidates.resize(positions.size())
	# A target must be in range at its actual position as well as at the
	# predicted impact. Once one is in range, all neighbours still count.
	if not _any_in_range(positions):
		_assigned.fill(null)
		for gun in _guns:
			gun.aim_point = Vector3.INF
		return
	var contacts := positions.duplicate()
	var heavies := PackedVector3Array()
	for index in range(positions.size()):
		var enemy := candidates[index]
		var point := positions[index]
		# Use a common horizon for the group density calculation only.
		# The final intercept uses the selected cannon and its firing tube.
		var lead := point.z / AsterBallistics.ARTILLERY_SPEED
		var predicted := point + velocities[index] * lead
		var ground := AsterTerrain.surface_height(point.x, point.z)
		var destination := ground if predicted.x == point.x and predicted.z == point.z else AsterTerrain.surface_height(predicted.x, predicted.z)
		predicted.y = destination + clampf(point.y - ground, 0.40, 1.8)
		positions[index] = predicted
		if enemy != null and enemy.is_heavy():
			heavies.append(predicted)
	var densities := AsterAssault.cluster_sizes(positions, radius * radius)
	var claimed := PackedVector3Array()
	for index in range(_guns.size()):
		var gun := _guns[index]
		if not gun.can_track():
			gun.aim_point = Vector3.INF
			_assigned[index] = null
			continue
		var best := _choose_position(gun, candidates, contacts, velocities, positions, densities, heavies, claimed, radius)
		_assigned[index] = candidates[best] if best >= 0 else null
		gun.aim_point = gun.predict(contacts[best], velocities[best]) if best >= 0 else Vector3.INF
		if best >= 0:
			claimed.append(gun.aim_point)

func _priority(target: AsterBug, total: int, heavy: int) -> Priority:
	if target != null and target.kind == AsterBug.Kind.SUPER_TANK:
		return Priority.SUPER_TANK
	if total >= _balance.barrage_group_minimum:
		return Priority.HEAVY_GROUP if heavy >= _balance.barrage_heavy_minimum else Priority.GROUP
	return Priority.HEAVY if target != null and target.is_heavy() else Priority.NONE

func _choose_position(gun: AsterDreadnought, candidates: Array[AsterBug], contacts: PackedVector3Array,
		velocities: PackedVector3Array, positions: PackedVector3Array, densities: PackedInt32Array, heavies: PackedVector3Array,
		claimed: PackedVector3Array, radius: float) -> int:
	var best := -1
	var best_priority := -Vector4.INF
	var spread := radius * 1.7
	var inner := radius * 0.40
	var radius_squared := radius * radius
	var ordered: Array[Vector4] = []
	var ripper_armor := _balance.ground_zone_armor[AsterDamage.Zone.BODY]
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
		var armor := target.body_armor() if target != null else ripper_armor
		var score := Vector4(-candidate.x, -candidate.y, armor, -candidate.z)
		if score <= best_priority or not gun.in_detection_range(contacts[index]) or not gun.can_hit(gun.predict(contacts[index], velocities[index])):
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
	var counts := Vector2i(1, int(candidates[index] != null and candidates[index].is_heavy()))
	for neighbor in range(positions.size()):
		if neighbor == index or point.distance_squared_to(positions[neighbor]) >= radius_squared \
				or contacts[index].distance_squared_to(contacts[neighbor]) >= radius_squared:
			continue
		if AsterArt.ray(world, origin, positions[neighbor], AsterArt.SOLID).is_empty():
			counts.x += 1
			counts.y += int(candidates[neighbor] != null and candidates[neighbor].is_heavy())
	return counts

static func _ground_target(enemy: AsterBug) -> bool:
	return is_instance_valid(enemy) and enemy.turret_visible() and enemy.is_rocket_target() \
		and enemy.hit_point().z > MIN_TARGET_Z
