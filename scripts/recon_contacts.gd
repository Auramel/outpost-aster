extends RefCounted
## Intelligence is sampled only while the sensor sees a subject. A lost contact
## keeps a timestamp and a point, never a pointer for silent reacquisition.

const Config := preload("res://scripts/fleet_config.gd")
const Viewer := preload("res://scripts/codex_viewer.gd")
const ACCENT := Color("#ffc375")
var frames: Dictionary[AsterBug, Rect2] = {}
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

func description() -> String:
	if is_instance_valid(subject):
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
	path.clear()
	caption = reason
	_details = ""

func _death(bug: AsterBug) -> void:
	frames.erase(bug)
	_locks.erase(bug)
	_drop("Цель уничтожена")

func _exited() -> void:
	_drop()

func select(point: Vector2) -> void:
	var nearest: AsterBug
	var distance := INF
	for bug: AsterBug in frames:
		if not is_instance_valid(bug) or bug.hp <= 0.0 or _locks[bug] != bug.generation:
			continue
		var frame := frames[bug]
		if not frame.grow(6.0).has_point(point):
			continue
		var d := point.distance_squared_to(frame.get_center())
		if d < distance:
			distance = d
			nearest = bug
	_drop()
	last_position = Vector2.INF
	if nearest:
		subject = nearest
		_generation = subject.generation
		subject.died.connect(_death)
		subject.tree_exiting.connect(_exited)
		_record()

func tick(game: Node, camera: Camera3D, delta: float, online: bool, viewing: bool) -> void:
	_now += delta
	if last_position.is_finite() and _now - _seen_at > Config.CONTACT_MEMORY:
		last_position = Vector2.INF
	if not online or not (viewing or is_instance_valid(subject)):
		if is_instance_valid(subject):
			_drop()
		frames.clear()
		_locks.clear()
		_next_scan = 0.0
		return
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
		var rect := Rect2(camera.unproject_position(at), Vector2.ZERO)
		for i in 8:
			rect = rect.expand(camera.unproject_position(box.get_endpoint(i)))
		frames[bug] = rect.grow(3.0)
		_locks[bug] = bug.generation

func _visible(bug: AsterBug, camera: Camera3D, game: Node) -> bool:
	if bug.hp <= 0.0 or not bug.is_visible_in_tree() or bug.is_queued_for_deletion():
		return false
	var at := bug.hit_point()
	var source := camera.global_position
	if not camera.is_position_in_frustum(at):
		return false
	var limit: float = game.daylight.visual_range(Config.MAX_SCAN_RANGE, game.recon.thermal)
	if source.distance_squared_to(at) > limit * limit:
		return false
	var hit := AsterArt.ray(camera.get_world_3d(), source, at,
		AsterArt.SOLID | AsterArt.SPAWN_SCREEN | AsterArt.ENEMY | AsterArt.TANK)
	return hit.is_empty() or hit.collider == bug

func _record() -> void:
	caption = AsterHUD.BUG_NAMES[subject.kind]
	_seen_at = _now
	last_position = _xz(subject.global_position)
	var direction := _xz(subject.velocity)
	var course := "стоит"
	if direction.length_squared() > .01:
		var heading := wrapf(rad_to_deg(atan2(direction.x, -direction.y)), 0.0, 360.0)
		course = "%03d° · %.1f м/с" % [roundi(heading) % 360, direction.length()]
	var wounds := PackedStringArray()
	var index := 0
	for organ in subject._organs:
		index += 1
		if organ.hp < organ.max_hp:
			wounds.append("%s %d · %d/%d" % [Viewer.ZONES[organ.zone], index, ceili(maxf(0, organ.hp)), ceili(organ.max_hp)])
	var target := _plan(subject)
	_details = "%d / %d HP   ·   броня %s\nКурс   %s\nЦель   %s\n%s" % [
		ceili(subject.hp), ceili(subject.max_hp), AsterUI.amount(subject.body_armor()), course, target,
		"Органы целы" if wounds.is_empty() else "\n".join(wounds)]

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
		if target is AsterPlayer:
			name = "оператор"
		elif target is AsterStructure or target is AsterEngineer or target is AsterAmmoDrone or target is AsterTurret:
			name = target.title
		else:
			name = "установка"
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
	if not is_instance_valid(subject):
		map.draw_string(AsterUI.font(), at + Vector2(12, -8), AsterUI.timer(_seen_at), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, ACCENT)
