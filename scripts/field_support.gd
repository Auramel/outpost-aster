extends Node3D
## A map click is only a preview. Both orders revalidate in the simulation
## before spending BO. Reserved rockets remain in the physical magazine.

const Products := preload("res://scripts/products.gd")
const SALVO := 12
const CHARGES := 10
const TRIGGER_SQ := 1.65 * 1.65
const FIELD_EXTENT := 7.8
const MINE_AREA := Rect2(-46., 21., 92., 84.)
const CONTACT_PERIOD := .10
const MINE_MODEL = preload("res://scripts/mine_model.gd")

class Field:
	var center: Vector2
	var charges: Array[Node3D] = []

var game: Node
var salvo_left := 0.0
var mines_left := 0.0
var aim := Vector3.INF
var fields: Array[Field] = []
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
	var count := 0
	for field in fields:
		count += field.charges.size()
	return count

func _position(at: Vector2, index: int) -> Vector3:
	var x := at.x + (index % 5 - 2) * 3.2 + (-.8 if index < 5 else .8)
	var z := at.y + (-1.6 if index < 5 else 1.6)
	return Vector3(x, AsterTerrain.surface_height(x, z), z)

func mine_refusal(at: Vector2) -> String:
	if fields.size() >= game.balance.minefield_limit:
		return "Достигнут лимит полей"
	if not at.is_finite() or not MINE_AREA.has_point(at):
		return "Выберите песок перед стеной"
	for other in fields:
		if absf(other.center.x - at.x) < 16. and absf(other.center.y - at.y) < 6.4:
			return "Здесь уже стоит поле"
	for index in CHARGES:
		var p := _position(at, index)
		var hit := AsterArt.ray(get_world_3d(), p + Vector3.UP * 4., p + Vector3.DOWN * 1., AsterArt.SOLID)
		if hit.is_empty() or absf(hit.position.y - p.y) > .25 or hit.normal.y < .91:
			return "Мешает рельеф"
	return ""

func order_mines(at: Vector2) -> bool:
	if not game.map_open() or mines_left > 0. or game.combat_points < game.balance.minefield_price:
		return false
	if not mine_refusal(at).is_empty():
		return false
	if _mine == null:
		_mine = MINE_MODEL.build()
	var field := Field.new()
	field.center = at
	for index in CHARGES:
		var p := _position(at, index)
		var hit := AsterArt.ray(get_world_3d(), p + Vector3.UP * 4., p + Vector3.DOWN, AsterArt.SOLID)
		var charge := MeshInstance3D.new()
		charge.mesh = _mine
		charge.visibility_range_end = 160.
		charge.position = hit.position
		charge.basis = Basis(Quaternion(Vector3.UP, hit.normal)) * Basis(Vector3.UP, index * 1.83)
		add_child(charge)
		field.charges.append(charge)
	fields.append(field)
	game.combat_points -= game.balance.minefield_price
	mines_left = game.balance.minefield_cooldown
	game.set_tuning(false)
	game.notify("Минное поле установлено · %d × %s" % [CHARGES, Products.title(&"mine")])
	return true

func tick(delta: float) -> void:
	salvo_left = maxf(0., salvo_left - delta)
	mines_left = maxf(0., mines_left - delta)
	if not _queue.is_empty():
		for turret in _queue.duplicate():
			if not is_instance_valid(turret) or not game.turrets.has(turret):
				_release(turret)
	if fields.is_empty():
		return
	_contact_left -= delta
	if _contact_left > 0.:
		return
	_contact_left += CONTACT_PERIOD
	for field: Field in fields.duplicate():
		for bug: AsterBug in game.assault.enemies.duplicate():
			if bug.hp <= 0. or bug.is_airborne():
				continue
			var at := Vector2(bug.global_position.x, bug.global_position.z)
			if at.distance_squared_to(field.center) > 100.:
				continue
			for i in range(field.charges.size() - 1, -1, -1):
				var charge := field.charges[i]
				var p := charge.position
				if at.distance_squared_to(Vector2(p.x, p.z)) > TRIGGER_SQ:
					continue
				# Consume before damage signals so another contact cannot reuse this charge.
				field.charges.remove_at(i)
				charge.hide()
				charge.queue_free()
				_detonate(p + Vector3.UP * .19)
				if bug.hp <= 0.:
					break
			if field.charges.is_empty():
				fields.erase(field)
				break

func _detonate(p: Vector3) -> void:
	detonated += 1
	var radius: float = game.balance.mine_radius
	game.effects.fragmentation_impact(p, Vector3.UP)
	game.dust.artillery(p)
	game.impact_audio.detonation(&"F3", p)
	for bug: AsterBug in game.assault.enemies.duplicate():
		if bug.hp <= 0. or bug.is_airborne():
			continue
		var point := bug.hit_point()
		var distance := point.distance_to(p)
		if distance < radius and AsterArt.ray(get_world_3d(), p, point, AsterArt.SOLID).is_empty():
			bug.damage(game.balance.mine_damage * lerpf(1., .36, distance / radius), point,
				point.direction_to(p), game.balance.mine_penetration, -1, true, self)

func draw_map(map: AsterTacticalMap, plot: Rect2) -> void:
	if map.mine_area:
		map._draw_bounds(MINE_AREA, plot, Color("#6fe9bb17"), Color("#78d8b7b0"))
	for field in fields:
		for charge in field.charges:
			var center := map._pixel(Vector2(charge.position.x, charge.position.z), plot)
			if plot.has_point(center):
				map.draw_circle(center, clampf(map.pixels_per_metre() * .66, 1.65, 5.), AsterUI.READY)
	if aim.is_finite():
		var marker := map._pixel(Vector2(aim.x, aim.z), plot)
		if plot.has_point(marker):
			map.draw_arc(marker, 8., 0., TAU, 24, AsterUI.DANGER, 2., true)
