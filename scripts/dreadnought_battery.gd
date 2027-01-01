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
	var weights := PackedByteArray()
	var armor := PackedFloat32Array()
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
			weights.append(2 if enemy.kind == AsterBug.Kind.SUPER_TANK else int(enemy.is_heavy()))
			armor.append(enemy.body_armor())
			positions.append(enemy.hit_point())
			velocities.append(enemy.velocity)
	var trial: Node = _game.assault.battle_trial
	if trial != null and trial.full_native:
		# Native targets have no node. Keep only the current scan, including
		# on the firing tick, so deaths cannot leave a target in the battery.
		var batch: Array = trial.pool.artillery(MIN_TARGET_Z, far_limit)
		if positions.is_empty():
			positions = batch[0]
			velocities = batch[1]
			weights = batch[2]
			armor = batch[3]
		else:
			positions.append_array(batch[0])
			velocities.append_array(batch[1])
			weights.append_array(batch[2])
			armor.append_array(batch[3])
	# A target must be in range at its actual position as well as at the
	# predicted impact. Once one is in range, all neighbours still count.
	if not _any_in_range(positions):
		_assigned.fill(null)
		for gun in _guns:
			gun.aim_point = Vector3.INF
		return
	var contacts := positions
	positions = PackedVector3Array()
	positions.resize(contacts.size())
	var native_counts: bool = trial != null and trial.full_native
	var heavies := PackedVector3Array()
	for index in range(positions.size()):
		var point := contacts[index]
		# Use a common horizon for the group density calculation only.
		# The final intercept uses the selected cannon and its firing tube.
		var lead := point.z / AsterBallistics.ARTILLERY_SPEED
		var predicted := point + velocities[index] * lead
		var ground := AsterTerrain.surface_height(point.x, point.z)
		var destination := ground if predicted.x == point.x and predicted.z == point.z else AsterTerrain.surface_height(predicted.x, predicted.z)
		predicted.y = destination + clampf(point.y - ground, 0.40, 1.8)
		positions[index] = predicted
		if not native_counts and weights[index] > 0:
			heavies.append(predicted)
	var densities: PackedInt32Array
	if native_counts:
		# T-5 shares one scan across guns. Total counts come first,
		# followed by heavy counts for the same predicted contacts.
		densities = trial.pool.artillery_counts(positions, weights, radius * radius)
	else:
		densities = AsterAssault.cluster_sizes(positions, radius * radius)
	# Only the group-to-neighbour rays share endpoints across guns.
	# Discard the cache on return, even if we replan on the next tick.
	var visible_groups: Dictionary[int, Vector2i] = {}
	var claimed := PackedVector3Array()
	for index in range(_guns.size()):
		var gun := _guns[index]
		if not gun.can_track():
			gun.aim_point = Vector3.INF
			_assigned[index] = null
			continue
		var best := _choose_position(gun, weights, armor, contacts, velocities, positions, densities, heavies, claimed, radius, visible_groups)
		_assigned[index] = candidates[best] if best >= 0 and best < candidates.size() else null
		if best >= 0:
			claimed.append(gun.aim_point)

func _priority(weight: int, total: int, heavy: int) -> Priority:
	if weight == 2:
		return Priority.SUPER_TANK
	if total >= _balance.barrage_group_minimum:
		return Priority.HEAVY_GROUP if heavy >= _balance.barrage_heavy_minimum else Priority.GROUP
	return Priority.HEAVY if weight > 0 else Priority.NONE

func _choose_position(gun: AsterDreadnought, weights: PackedByteArray, protection: PackedFloat32Array, contacts: PackedVector3Array,
		velocities: PackedVector3Array, positions: PackedVector3Array, densities: PackedInt32Array, heavies: PackedVector3Array,
		claimed: PackedVector3Array, radius: float, visible_groups: Dictionary[int, Vector2i]) -> int:
	var best := -1
	var best_aim := Vector3.INF
	var best_priority := -Vector4.INF
	var spread := radius * 1.7
	var inner := radius * 0.40
	var radius_squared := radius * radius
	var ordered: Array[Vector4] = []
	var origin := gun.global_position
	var reach := gun.detection_range()
	var limit := reach * reach
	var n := positions.size()
	var paired := densities.size() == 2 * n
	for index in range(n):
		# Keep out-of-range neighbours in the density and visibility
		# tests, but do not sort them as candidate centres for this gun.
		var distance := contacts[index].distance_squared_to(origin)
		if distance > limit:
			continue
		var point := positions[index]
		var total := densities[index]
		var heavy := 0
		if paired:
			heavy = densities[n + index]
		elif total >= _balance.barrage_group_minimum and heavies.size() >= _balance.barrage_heavy_minimum:
			for contact in heavies:
				if point.distance_squared_to(contact) < radius_squared:
					heavy += 1
					if heavy == _balance.barrage_heavy_minimum:
						break
		var category := _priority(weights[index], total, heavy)
		if category == Priority.NONE:
			continue
		var overlap := 0.0
		for previous in claimed:
			overlap += _balance.barrage_overlap_penalty * (1.0 - smoothstep(inner, spread, point.distance_to(previous)))
		# A lone heavy keeps the original armour tie-break even next to one light escort.
		var density := total if category != Priority.HEAVY else 1
		ordered.append(Vector4(-category, overlap - density, distance, index))
	ordered.sort()
	for candidate in ordered:
		if -candidate.x < best_priority.x or (-candidate.x == best_priority.x and -candidate.y < best_priority.y):
			break
		var index := int(candidate.w)
		var armor := protection[index]
		var score := Vector4(-candidate.x, -candidate.y, armor, -candidate.z)
		if score <= best_priority:
			continue
		# The range is fixed for this synchronous scan. Check the actual
		# lead against the same limit as the original contact.
		var intercept := gun.predict(contacts[index], velocities[index])
		if not gun.can_hit(intercept, limit):
			continue
		# Density is an upper bound until screened or diverging neighbours
		# are removed. Only cast rays for a candidate that can still win.
		if densities[index] >= _balance.barrage_group_minimum:
			if not visible_groups.has(index):
				visible_groups[index] = _visible_group(index, weights, contacts, positions, radius_squared)
			var group := visible_groups[index]
			var category := _priority(weights[index], group.x, group.y)
			if category == Priority.NONE:
				continue
			score.x = category
			score.y -= densities[index] - (group.x if category != Priority.HEAVY else 1)
		if score > best_priority:
			best_priority = score
			best = index
			best_aim = intercept
	gun.aim_point = best_aim
	return best

func _visible_group(index: int, weights: PackedByteArray, contacts: PackedVector3Array,
		positions: PackedVector3Array, radius_squared: float) -> Vector2i:
	var world: World3D = _game.get_world_3d()
	var point := positions[index]
	var origin := point + Vector3.UP * 0.08
	var counts := Vector2i(1, int(weights[index] > 0))
	for neighbor in range(positions.size()):
		if neighbor == index or point.distance_squared_to(positions[neighbor]) >= radius_squared \
				or contacts[index].distance_squared_to(contacts[neighbor]) >= radius_squared:
			continue
		if AsterArt.ray(world, origin, positions[neighbor], AsterArt.SOLID).is_empty():
			counts.x += 1
			counts.y += int(weights[neighbor] > 0)
	return counts

static func _ground_target(enemy: AsterBug) -> bool:
	return is_instance_valid(enemy) and enemy.turret_visible() and enemy.is_rocket_target() \
		and enemy.hit_point().z > MIN_TARGET_Z
