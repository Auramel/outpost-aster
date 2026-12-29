extends RefCounted
## Intelligence is sampled only while the sensor sees a subject. A lost contact
## keeps a timestamp and a point, never a pointer for silent reacquisition.

const Config := preload("res://scripts/fleet_config.gd")
const Viewer := preload("res://scripts/codex_viewer.gd")
const ACCENT := Color("#ffc375")
enum Stage { INCOMING, FRONT, APPROACH, CROSS, INSIDE, TRANSIT, RAMP, LEDGE, DROP }
var frames := {}
var swarm_id := 0
var _game: Node
var _pool: AsterSwarmMarch
var subject: AsterBug
var last_position := Vector2.INF
var caption := ""
var path := PackedVector2Array()
var _details := ""
var _seen_at := 0.0
var _now := 0.0
var _next_scan := 0.0
var _locks: Dictionary[AsterBug, int] = {}
var _generation := -1

func _tracking() -> bool:
	return swarm_id != 0 or is_instance_valid(subject)

func description() -> String:
	if _tracking():
		return _details
	return "Последняя отметка   %s\nX %.0f   ·   Z %.0f" % [
		AsterUI.timer(_seen_at), last_position.x, last_position.y]

func _drop(reason := "Потеря контакта") -> void:
	if is_instance_valid(subject):
		if subject.died.is_connected(_death):
			subject.died.disconnect(_death)
		if subject.tree_exiting.is_connected(_exited):
			subject.tree_exiting.disconnect(_exited)
	subject = null
	if swarm_id != 0:
		_game.assault.bug_defeated.disconnect(_defeated)
		swarm_id = 0
	path.clear()
	caption = reason
	_details = ""

func _death(bug: AsterBug) -> void:
	frames.erase(bug)
	_locks.erase(bug)
	_drop("Цель уничтожена")

func _exited() -> void:
	_drop()

func _defeated(_point: Vector3, _kind: int, _source: Node3D) -> void:
	if _pool.resolve(swarm_id) < 0:
		frames.erase(swarm_id)
		_drop("Цель уничтожена")

func valid(contact: Variant) -> bool:
	if contact is int:
		return _pool != null and _pool.resolve(contact) >= 0
	return is_instance_valid(contact) and contact.hp > 0.0 and _locks[contact] == contact.generation

func select(point: Vector2) -> void:
	var nearest: Variant
	var distance := INF
	for bug in frames:
		if not valid(bug):
			continue
		var frame: Rect2 = frames[bug]
		if not frame.grow(6.0).has_point(point):
			continue
		var d := point.distance_squared_to(frame.get_center())
		if d < distance:
			distance = d
			nearest = bug
	_drop()
	last_position = Vector2.INF
	if nearest is int:
		swarm_id = nearest
		_game.assault.bug_defeated.connect(_defeated)
		_record_swarm(_pool.track(swarm_id))
	elif nearest:
		subject = nearest
		_generation = subject.generation
		subject.died.connect(_death)
		subject.tree_exiting.connect(_exited)
		_record()

func tick(game: Node, camera: Camera3D, delta: float, online: bool, viewing: bool) -> void:
	_now += delta
	if last_position.is_finite() and _now - _seen_at > Config.CONTACT_MEMORY:
		last_position = Vector2.INF
	if not online or not (viewing or _tracking()):
		if _tracking():
			_drop()
		frames.clear()
		_locks.clear()
		_next_scan = 0.0
		return
	_game = game
	var trial: Node = game.assault.battle_trial
	var pool: AsterSwarmMarch = trial.pool if trial != null and trial.full_native else null
	if pool != _pool:
		if swarm_id != 0:
			_drop()
		_pool = pool
		_next_scan = 0.
	if swarm_id != 0:
		var aim := _pool.track(swarm_id)
		if aim.is_empty():
			_drop("Цель уничтожена")
		elif not _in_view(aim[0], camera, game, null, swarm_id):
			_drop()
		else:
			_record_swarm(aim)
	if is_instance_valid(subject):
		if subject.generation != _generation or subject.hp <= 0.0 or not _visible(subject, camera, game):
			_drop()
		else:
			_record()
	if not viewing:
		frames.clear()
		_locks.clear()
		return
	_next_scan -= delta
	if _next_scan > 0.0:
		return
	_next_scan = Config.SCAN_PERIOD
	frames.clear()
	_locks.clear()
	for bug: AsterBug in game.assault.enemies:
		if not is_instance_valid(bug) or not _visible(bug, camera, game):
			continue
		var at := bug.hit_point()
		var box := AABB(at, Vector3.ZERO)
		# Project a single aggregate AABB after combining the visible articulated parts.
		bug.sync_joints()
		for part in bug._parts:
			if part.visual.is_visible_in_tree():
				box = box.merge(part.visual.global_transform * part.box)
		frames[bug] = _project(camera, at, box)
		_locks[bug] = bug.generation
	if _pool != null:
		var batch := _pool.contacts()
		var ids: PackedInt64Array = batch[0]
		var points: PackedVector3Array = batch[1]
		for i in ids.size():
			if _in_view(points[i], camera, game, null, ids[i]):
				frames[ids[i]] = _project(camera, points[i], _pool.bounds(ids[i]))

func _project(camera: Camera3D, at: Vector3, box: AABB) -> Rect2:
	var rect := Rect2(camera.unproject_position(at), Vector2.ZERO)
	for i in 8:
		rect = rect.expand(camera.unproject_position(box.get_endpoint(i)))
	return rect.grow(3.0)

func _visible(bug: AsterBug, camera: Camera3D, game: Node) -> bool:
	if bug.hp <= 0.0 or not bug.is_visible_in_tree() or bug.is_queued_for_deletion():
		return false
	return _in_view(bug.hit_point(), camera, game, bug, 0)

func _in_view(at: Vector3, camera: Camera3D, game: Node, bug: AsterBug, id: int) -> bool:
	var source := camera.global_position
	if not camera.is_position_in_frustum(at):
		return false
	var limit: float = game.daylight.visual_range(Config.MAX_SCAN_RANGE, game.recon.thermal)
	if source.distance_squared_to(at) > limit * limit:
		return false
	var hit := AsterArt.ray(camera.get_world_3d(), source, at,
		AsterArt.SOLID | AsterArt.SPAWN_SCREEN | AsterArt.ENEMY | AsterArt.TANK)
	if not hit.is_empty() and hit.collider != bug:
		return false
	if _pool != null:
		var blocker := _pool.trace(source, at if hit.is_empty() else hit.position)
		if not blocker.is_empty() and blocker.swarm_id != id:
			return false
	return true

func _record() -> void:
	caption = AsterHUD.BUG_NAMES[subject.kind]
	_seen_at = _now
	last_position = _xz(subject.global_position)
	var wounds := PackedStringArray()
	var index := 0
	for organ in subject._organs:
		index += 1
		if organ.hp < organ.max_hp:
			wounds.append("%s %d · %d/%d" % [Viewer.ZONES[organ.zone], index, ceili(maxf(0, organ.hp)), ceili(organ.max_hp)])
	_describe(subject.hp, subject.max_hp, subject.body_armor(), _xz(subject.velocity), _plan(subject), wounds)

func _record_swarm(aim: PackedVector3Array) -> void:
	var data := _pool.recon(swarm_id)
	if data.is_empty():
		_drop()
		return
	var balance: AsterBalance = _game.balance
	caption = AsterHUD.BUG_NAMES[AsterBug.Kind.GROUND]
	_seen_at = _now
	last_position = _xz(aim[0])
	var direction := _xz(aim[1])
	var wounds := PackedStringArray()
	var loss: PackedFloat32Array = data.loss
	for i in loss.size():
		if loss[i] > 0.:
			var zone := AsterDamage.Zone.TAIL if i == 0 else AsterDamage.Zone.LEG
			var total := balance.tail_hp if i == 0 else balance.leg_hp
			wounds.append("%s %d · %d/%d" % [Viewer.ZONES[zone], i + 1, ceili(maxf(0., total - loss[i])), ceili(total)])
	path.clear()
	path.append(last_position)
	_route(data.path, 0)
	if path.size() < 2 and direction.length() > .1:
		path.append(last_position + direction * 1.5)
	var name := "не установлена"
	var target: Node3D
	if data.target != 0 and is_instance_id_valid(data.target):
		target = instance_from_id(data.target)
	elif data.searching:
		name = "оператор"
	elif data.stage == Stage.INCOMING:
		name = "выход в долину"
	elif data.stage in [Stage.FRONT, Stage.APPROACH, Stage.CROSS] and data.wall >= 0 and data.wall < _game.walls.size():
		target = _game.walls[data.wall]
	elif data.stage == Stage.INSIDE:
		name = "ворота бункера"
	elif data.stage == Stage.RAMP and data.gun != 0 and is_instance_id_valid(data.gun):
		target = instance_from_id(data.gun)
	if is_instance_valid(target):
		name = _target_name(target)
	_describe(_pool.health(swarm_id), balance.ground_hp, balance.ground_zone_armor[AsterDamage.Zone.BODY], direction, name, wounds)

func _describe(hp: float, maximum: float, armor: float, direction: Vector2, target: String, wounds: PackedStringArray) -> void:
	var course := "стоит"
	if direction.length_squared() > .01:
		var heading := wrapf(rad_to_deg(atan2(direction.x, -direction.y)), 0.0, 360.0)
		course = "%03d° · %.1f м/с" % [roundi(heading) % 360, direction.length()]
	_details = "%d / %d HP   ·   броня %s\nКурс   %s\nЦель   %s\n%s" % [
		ceili(hp), ceili(maximum), AsterUI.amount(armor), course, target,
		"Органы целы" if wounds.is_empty() else "\n".join(wounds)]

func _target_name(target: Node3D) -> String:
	if target is AsterPlayer:
		return "оператор"
	if target is AsterStructure or target is AsterEngineer or target is AsterAmmoDrone or target is AsterTurret:
		return target.title
	return "установка"

func _plan(bug: AsterBug) -> String:
	path.clear()
	path.append(last_position)
	var target: Node3D
	var name := "не установлена"
	if bug is AsterSpecialFlyer and bug.kind == AsterBug.Kind.TRANSPORTER and is_instance_valid(bug._passenger):
		_route(bug._delivery_route, bug._delivery_step)
		name = "точка высадки"
	elif bug is AsterFlyingBug and is_instance_valid(bug._victim):
		target = bug._victim
	elif is_instance_valid(bug._attack_target) and bug._windup_left + bug._strike_left > 0.0:
		target = bug._attack_target
	elif bug is AsterSpecialBug and is_instance_valid(bug._target) and bug.state not in [&"front", &"incoming"]:
		target = bug._target
	elif bug._player_search_left > 0.0:
		name = "оператор"
	elif bug.state == &"incoming":
		name = "выход в долину"
	elif bug.state in [&"front", &"approach", &"cross"] and is_instance_valid(bug.wall):
		target = bug.wall
	elif bug.state == &"inside":
		name = "ворота бункера"
	elif bug.state == &"ramp":
		target = bug._ramp_turret
	if is_instance_valid(target):
		name = _target_name(target)
	if bug._detour_index < bug._detour.size():
		_route(bug._detour, bug._detour_index)
	elif bug.state == &"incoming" and bug._player_search_left <= 0.0:
		_route(bug._entry, bug._entry_index)
	elif bug.state == &"return_to_transit":
		_route(bug._transit_return, bug._transit_index)
	elif bug.motion_goal.is_finite():
		path.append(_xz(bug.motion_goal))
	elif bug is AsterFlyingBug and bug.state == &"dive" and is_instance_valid(target):
		path.append(_xz(target.global_position))
	if path.size() < 2 and _xz(bug.velocity).length() > .1:
		path.append(last_position + _xz(bug.velocity) * 1.5)
	return name

func _route(points: PackedVector3Array, first: int) -> void:
	for i in range(first, points.size()):
		path.append(_xz(points[i]))

func _xz(point: Vector3) -> Vector2:
	return Vector2(point.x, point.z)

func draw_map(map: Control, plot: Rect2) -> void:
	if not last_position.is_finite():
		return
	for i in range(1, path.size()):
		var a: Vector2 = map._pixel(path[i - 1], plot)
		var b: Vector2 = map._pixel(path[i], plot)
		map.draw_dashed_line(a, b, ACCENT, 2.0, 5.0, true, true)
	var at: Vector2 = map._pixel(last_position, plot)
	map.draw_arc(at, 10.0, 0, TAU, 28, ACCENT, 2, true)
	if not _tracking():
		map.draw_string(AsterUI.font(), at + Vector2(12, -8), AsterUI.timer(_seen_at), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, ACCENT)
