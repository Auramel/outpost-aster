extends Node3D
## Salvos reserve physical rockets. Each paid perimeter slot survives loss of its carrier.

const Products := preload("res://scripts/products.gd")
const SALVO := 12
const Perimeter := preload("res://scripts/perimeter.gd")
const CONTACT_PERIOD := .10
const MINE_MODEL = preload("res://scripts/mine_model.gd")

var sites: Array[Transform3D] = []
var active: Dictionary[int, MeshInstance3D] = {}
# Zero is prepaid but unclaimed. Positive values identify the sole carrier.
var pending: Dictionary[int, int] = {}
var cargo: Dictionary[int, MeshInstance3D] = {}
var surveyed := false
var game: Node
var salvo_left := 0.0
var aim := Vector3.INF
var launched := 0
var detonated := 0
var _queue: Array[AsterTurret] = []
var _reserved: Dictionary[AsterTurret, int] = {}
var _contact_left := 0.0
var _mine: ArrayMesh

func reserved(turret: AsterTurret) -> bool:
	return _reserved.has(turret)

func _ground(at: Vector2) -> Vector3:
	return Vector3(at.x, AsterTerrain.surface_height(at.x, at.y) + .20, at.y)

func _can_aim(turret: AsterTurret, point: Vector3) -> bool:
	var pivot := turret._head.global_position
	if pivot.distance_squared_to(point) > turret.detection_range() ** 2:
		return false
	var direction := AsterBallistics.rocket_velocity(pivot, point).normalized()
	var pose := Basis(Vector3.UP, atan2(-direction.x, -direction.z)) * Basis(Vector3.RIGHT, asin(direction.y))
	for side: float in [1., -1.]:
		if not turret._clear_arc(get_world_3d(), pivot + pose * turret._muzzle(side), point):
			return false
	return true

func candidates(at: Vector2) -> Array[AsterTurret]:
	var result: Array[AsterTurret] = []
	var picked := at.is_finite()
	if picked and (not AsterOrbitalStrike.in_map(at) or at.y < AsterTerrain.OUTWORK_APPROACH_Z):
		return result
	for turret: AsterTurret in game.turrets:
		if turret.tuning.type != AsterTurretTuning.Type.BULBA or not turret.ready_to_fire():
			continue
		if turret.hp <= 0. or not turret._mount_ready() or turret.rounds < SALVO or reserved(turret):
			continue
		if turret._salvo_left or turret._shot_timer > 0. or (picked and not _can_aim(turret, _ground(at))):
			continue
		result.append(turret)
	return result

func availability(at: Vector2, ready: Array[AsterTurret]) -> String:
	var states := PackedStringArray()
	for t: AsterTurret in game.turrets:
		if t.tuning.type != AsterTurretTuning.Type.BULBA:
			continue
		var text := "готова"
		if t.rebuilding or not t._mount_ready():
			text = "ремонт"
		elif t.fault.severity:
			text = "клин"
		elif reserved(t) or t._salvo_left > 0:
			text = "огонь"
		elif t.reload_left > 0. or t._shot_timer > 0.:
			text = AsterUI.timer(maxf(t.reload_left, t._shot_timer))
		elif not t.has_box or t.rounds < SALVO:
			text = "%d/12" % t.rounds
		elif at.is_finite() and not ready.has(t):
			text = "нет дуги"
		states.append("№%d %s" % [t.site.ordinal, text])
	return "   ·   ".join(states) if not states.is_empty() else "На базе пока нет %s" % Products.code(&"bulba")

func order_salvo(at: Vector2) -> bool:
	if not game.map_open() or not at.is_finite() or salvo_left > 0. or not _queue.is_empty():
		return false
	if game.combat_points < game.balance.salvo_price:
		return false
	var ready := candidates(at)
	if ready.is_empty():
		return false
	aim = _ground(at)
	launched = 0
	for turret in ready:
		turret.target = null
		_reserved[turret] = SALVO
		_queue.append(turret)
	game.combat_points -= game.balance.salvo_price
	salvo_left = game.balance.salvo_cooldown
	game.set_tuning(false)
	game.notify("%s · огонь по координатам · %d ракет" % [Products.title(&"bulba"), SALVO * ready.size()])
	return true

func _release(turret: AsterTurret) -> void:
	_reserved.erase(turret)
	_queue.erase(turret)
	if is_instance_valid(turret):
		turret._finish_bulba_salvo()
		turret._search = 0.
	if _queue.is_empty():
		aim = Vector3.INF
		game.notify("%s · выпущено ракет по приказу · %d" % [Products.title(&"bulba"), launched])

func guide(turret: AsterTurret, delta: float) -> bool:
	if not reserved(turret):
		return false
	var pivot := turret._head.global_position
	var detection := turret.detection_range()
	if not turret.ready_to_fire() or turret.hp <= 0. or not turret._mount_ready() \
			or turret.rounds < _reserved[turret] or pivot.distance_squared_to(aim) > detection * detection:
		_release(turret)
		return true
	var direction := AsterBallistics.rocket_velocity(pivot, aim).normalized()
	var yaw := atan2(-direction.x, -direction.z)
	var pitch := asin(direction.y)
	var step: float = game.balance.turret_turn_speed * .68 * delta
	turret._head.rotation.y = rotate_toward(turret._head.rotation.y, yaw, step)
	turret._set_elevation(move_toward(turret._elevation.rotation.x, pitch, step))
	if _queue.front() != turret or game._rocket_launch_wait > 0. \
			or absf(angle_difference(turret._head.rotation.y, yaw)) > .16 or absf(turret._elevation.rotation.x - pitch) > .16:
		return true
	# Rotate only after a real shot, sharing the autonomous launcher and global cadence.
	turret._salvo_aim = aim
	turret._salvo_left = _reserved[turret]
	var before := turret.rounds
	turret._launch_bulba(detection)
	if turret.rounds < before:
		launched += 1
		_reserved[turret] -= 1
		_queue.push_back(_queue.pop_front())
	if turret._salvo_left == 0:
		_release(turret)
	return true

func mine_count() -> int:
	return active.size()

func quote() -> int:
	return (sites.size() - active.size() - pending.size()) * Perimeter.PRICE

func order_mines(shown_price: int) -> bool:
	if not game.map_open() or shown_price <= 0 or shown_price != quote() or game.combat_points < shown_price:
		return false
	for index in sites.size():
		if not active.has(index) and not pending.has(index):
			pending[index] = 0
	game.combat_points -= shown_price
	game.notify("Минирование периметра · оплачено %d × %s" % [int(shown_price / Perimeter.PRICE), Products.code(&"mine")])
	return true

func claim(robot: AsterEngineer) -> int:
	if robot.mine_slot >= 0 or robot.mining_suspended or robot.hp <= 0. or pending.values().has(robot.number):
		return -1
	for index in pending:
		if pending[index] == 0:
			pending[index] = robot.number
			return index
	return -1

func release(index: int, owner: int) -> void:
	if pending.get(index) == owner:
		if cargo.has(index):
			cargo[index].hide()
			cargo[index].queue_free()
			cargo.erase(index)
		# Retry blocked approaches after the other sites.
		pending.erase(index)
		pending[index] = 0

func pickup(index: int, owner: int) -> MeshInstance3D:
	if owner <= 0 or pending.get(index) != owner or cargo.has(index):
		return null
	if _mine == null:
		_mine = MINE_MODEL.build()
	var charge := MeshInstance3D.new()
	charge.mesh = _mine
	charge.visibility_range_end = 160.
	add_child(charge)
	cargo[index] = charge
	return charge

func install(index: int, owner: int, charge: MeshInstance3D) -> bool:
	if pending.get(index) != owner or not is_instance_valid(charge) or cargo.get(index) != charge:
		return false
	pending.erase(index)
	cargo.erase(index)
	charge.global_transform = sites[index]
	active[index] = charge
	return true

func tick(delta: float) -> void:
	salvo_left = maxf(0., salvo_left - delta)
	if not surveyed:
		sites = Perimeter.survey(game.engineering)
		surveyed = true
	if not _queue.is_empty():
		for turret in _queue.duplicate():
			if not is_instance_valid(turret) or not game.turrets.has(turret):
				_release(turret)
	if active.is_empty():
		return
	_contact_left -= delta
	if _contact_left > 0.:
		return
	_contact_left += CONTACT_PERIOD
	var armed := active.keys()
	if game.assault.battle_trial != null:
		for index: int in armed:
			var p := sites[index].origin
			if game.assault.battle_trial.full_native:
				if not game.assault.battle_trial.pool.along(p, p, sqrt(Perimeter.TRIGGER_SQ), true).is_empty():
					var charge := active[index]
					active.erase(index)
					charge.hide()
					charge.queue_free()
					_detonate(p + Vector3.UP * .19)
			else:
				game.assault.battle_trial.nearby(p, sqrt(Perimeter.TRIGGER_SQ))
	for bug: AsterBug in game.assault.enemies.duplicate():
		if not bug.is_ground_target():
			continue
		var at := Vector2(bug.global_position.x, bug.global_position.z)
		for index: int in armed:
			var p := sites[index].origin
			if at.distance_squared_to(Vector2(p.x, p.z)) > Perimeter.TRIGGER_SQ or not active.has(index):
				continue
			var charge := active[index]
			active.erase(index)
			charge.hide()
			charge.queue_free()
			_detonate(p + Vector3.UP * .19)
			if bug.hp <= 0.:
				break

func _detonate(p: Vector3) -> void:
	detonated += 1
	var radius: float = game.balance.mine_radius
	if game.assault.battle_trial != null:
		game.assault.battle_trial.splash(p, Vector3.ZERO, game.balance.mine_damage, radius, game.balance.mine_penetration, self)
	game.effects.fragmentation_impact(p, Vector3.UP)
	game.dust.artillery(p)
	game.impact_audio.detonation(&"F3", p)
	for bug: AsterBug in game.assault.enemies.duplicate():
		if not bug.is_ground_target():
			continue
		var point := bug.hit_point()
		var distance := point.distance_to(p)
		if distance < radius and AsterArt.ray(get_world_3d(), p, point, AsterArt.SOLID).is_empty():
			bug.damage(game.balance.mine_damage * lerpf(1., .36, distance / radius), point,
				point.direction_to(p), game.balance.mine_penetration, -1, true, self)

func draw_map(map: AsterTacticalMap, plot: Rect2) -> void:
	for index in sites.size():
		if not active.has(index) and not pending.has(index):
			continue
		var point := sites[index].origin
		var center := map._pixel(Vector2(point.x, point.z), plot)
		if plot.has_point(center):
			var radius := clampf(map.pixels_per_metre() * .66, 1.65, 5.)
			if active.has(index):
				map.draw_circle(center, radius, AsterUI.READY)
			else:
				map.draw_arc(center, radius, 0., TAU, 12, AsterUI.WARNING, 1., true)
	if aim.is_finite():
		var marker := map._pixel(Vector2(aim.x, aim.z), plot)
		if plot.has_point(marker):
			map.draw_arc(marker, 8., 0., TAU, 24, AsterUI.DANGER, 2., true)
