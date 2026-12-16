class_name AsterSpecialBug
extends AsterBug

const DIG_TIME := 1.25
const THROW_TIME := 0.44
const RAM_WINDUP := 0.46
const RAM_BACKUP := 4.8
const SHOOT_WINDUP := 0.41
const TANK_RADIUS := 0.90
const TANK_LENGTH := 2.80
const TANK_CAVE_RADIUS := 0.68
const TANK_CAVE_LENGTH := 2.24
# The authored cave guides retain their original first 26 metres before
# joining the open valley path.
const TANK_CAVE_CLEARANCE := 26.0
const LIMB_SHADOW_DISTANCE := 16.0

var _target: Node3D
var _action_left := 0.0
var _cooldown := 0.0
var _quills_disabled := false
var _cover := Vector3.INF
var _firing_position := Vector3.INF
var _quills_left := 0
var _march_state: StringName = &"front"
var _charge_direction := Vector3.ZERO
var _charge_speed := 0.0
var _rock: MeshInstance3D
var _scoop_socket: Node3D
var _quills: MeshInstance3D
var _tank_body: CollisionShape3D
var _tank_in_cave := false
var _tank_cave_exit_z := 0.0
var _tank_scale := 1.0
var _limb_meshes: Array[MeshInstance3D] = []
var _limb_shadows := true

func setup(game: Node, enemy_kind: Kind, formation_offset: Vector2) -> void:
	if enemy_kind == Kind.SUPER_TANK:
		_tank_scale = game.balance.super_tank_scale
	super.setup(game, enemy_kind, formation_offset)
	match kind:
		Kind.TANK, Kind.SUPER_TANK:
			var huge := kind == Kind.SUPER_TANK
			max_hp = _balance.super_tank_hp if huge else _balance.tank_hp
			_speed = _balance.super_tank_speed if huge else _balance.tank_speed
			_power = _balance.super_tank_damage if huge else _balance.tank_damage
			collision_layer |= AsterArt.TANK
		Kind.RAM:
			max_hp = _balance.ram_hp
			_speed = _balance.ram_speed
			_power = _balance.ram_damage
			collision_mask |= AsterArt.ACCESS
		Kind.CATAPULT:
			max_hp = _balance.catapult_hp
			_speed = _balance.catapult_speed
		Kind.SHOOTER:
			max_hp = _balance.shooter_hp
	hp = max_hp

func _build_hitbox() -> void:
	if kind == Kind.RAM:
		var body := CollisionShape3D.new()
		var capsule := CapsuleShape3D.new()
		capsule.radius = 0.49
		capsule.height = 2.36
		body.shape = capsule
		body.position = Vector3(0.0, 0.55, -0.20)
		body.rotation.x = PI * 0.5
		add_child(body)
		return
	if not is_tank():
		super._build_hitbox()
		return
	var shape := CapsuleShape3D.new()
	_tank_body = CollisionShape3D.new()
	_tank_body.shape = shape
	_tank_body.rotation.x = PI * 0.5
	add_child(_tank_body)
	_fit_tank(false)

func _build_shell() -> void:
	if kind == Kind.SHOOTER:
		super._build_shell()
		_quills = _new_part(_look, &"Quills", &"shooter_quills", Vector3.ZERO, Vector3.ONE, true, &"shooter_quills")
		_register_organ(Zone.QUILL, _balance.quill_organ_hp, [_quills])
		return
	var shell_parts: Dictionary = {Kind.TANK: &"tank_shell", Kind.SUPER_TANK: &"tank_shell", Kind.RAM: &"ram_shell", Kind.CATAPULT: &"catapult_shell"}
	_shell = _new_part(_look, &"Body", shell_parts[kind])
	_build_jaws()
	_shell.lod_bias = 0.69
	var body_scale := Vector3.ONE
	match kind:
		Kind.TANK, Kind.SUPER_TANK:
			body_scale = Vector3(2.4, 1.71, 1.83)
		Kind.RAM:
			body_scale = Vector3(1.34, 1.13, 1.12)
		Kind.CATAPULT:
			body_scale = Vector3(1.02, 0.99, 1.04)
	var leg_strength := _balance.leg_hp
	if kind == Kind.TANK:
		leg_strength = _balance.tank_leg_hp
	elif kind == Kind.SUPER_TANK:
		leg_strength = _balance.super_tank_leg_hp
		_look.scale = Vector3.ONE * _tank_scale

	elif kind == Kind.RAM:
		leg_strength = _balance.ram_leg_hp
	for side: float in [-1.0, 1.0]:
		var sockets: Array[Vector3] = [Vector3(0.29, 0.52, -0.51), Vector3(0.39, 0.52, -0.09), Vector3(0.35, 0.51, 0.47)]
		for index in range(sockets.size()):
			var joint := Node3D.new()
			joint.position = sockets[index] * body_scale * Vector3(side, 1.0, 1.0)
			_look.add_child(joint)
			_legs.append(joint)
			var part := &"siege_claw" if index == 0 else &"siege_leg"
			var module: StringName = [&"Fore", &"Mid", &"Hind"][index]
			var limb := _new_part(joint, module, part, Vector3.ZERO, body_scale * Vector3(side, 1.0, 1.0),
				true, part)
			limb.lod_bias = 0.55
			_limb_meshes.append(limb)
			_register_organ(Zone.LEG, leg_strength, [limb])
	_tail.position = Vector3(0, 0.55, 0.56) * body_scale
	_look.add_child(_tail)
	_sting = Node3D.new()
	_tail.add_child(_sting)
	if kind == Kind.CATAPULT:
		_sting.position = Vector3(0, 0.53, 0.92)
		var tail_model := _new_part(_tail, &"Tail", &"catapult_tail", Vector3.ZERO, Vector3.ONE, true, &"catapult_tail")
		var scoop_model := _new_part(_sting, &"Scoop", &"catapult_scoop", Vector3.ZERO, Vector3.ONE, true, &"catapult_scoop")
		_register_organ(Zone.TAIL, _balance.catapult_tail_hp, [tail_model, scoop_model])
		_scoop_socket = Node3D.new()
		_scoop_socket.position = Vector3(0, 0.19, 0.18)
		_sting.add_child(_scoop_socket)
		_rock = _new_part(_look, &"Rock", &"bug_rock", Vector3.ZERO, Vector3.ONE * 0.56)
		_rock.hide()

func hit_point() -> Vector3:
	return global_position + Vector3.UP * (1.04 * _tank_scale if is_tank() else 0.64)

func set_entry_path(points: PackedVector3Array, confined_points := 0) -> void:
	super.set_entry_path(points, confined_points)
	if is_tank() and not points.is_empty():
		var approach := points[0] - global_position
		rotation.y = atan2(-approach.x, -approach.z)
		_tank_cave_exit_z = global_position.z - TANK_CAVE_CLEARANCE
		_fit_tank(kind == Kind.TANK)

func _fit_tank(in_cave: bool) -> void:
	_tank_in_cave = in_cave
	var collider := _tank_body.shape as CapsuleShape3D
	collider.radius = (TANK_CAVE_RADIUS if in_cave else TANK_RADIUS) * _tank_scale
	collider.height = (TANK_CAVE_LENGTH if in_cave else TANK_LENGTH) * _tank_scale
	_tank_body.position = Vector3(0.0, collider.radius + 0.02, 0.04)

func _follow_entry(delta: float) -> void:
	super._follow_entry(delta)
	if not _tank_in_cave:
		return
	if state != &"incoming" or global_position.z < _tank_cave_exit_z:
		_fit_tank(false)

func _rock_clearance() -> float:
	if is_tank():
		return (TANK_CAVE_RADIUS if _tank_in_cave else TANK_RADIUS) * _tank_scale + 0.14
	return super._rock_clearance()

func _melee_reach() -> float:
	return 2.35 * _tank_scale if is_tank() else super._melee_reach()

func _find_nearby_platform() -> bool:
	return kind != Kind.SUPER_TANK and super._find_nearby_platform()

func _wall_standoff() -> float:
	return 2.06 * _tank_scale if is_tank() else super._wall_standoff()

func _turn(direction: Vector3, delta: float) -> void:
	if is_tank() and direction.length_squared() > 0.0001:
		var turn_speed := 4.0 if _tank_in_cave else 2.0
		rotation.y = rotate_toward(rotation.y, atan2(-direction.x, -direction.z), turn_speed * delta)
	elif not is_tank():
		super._turn(direction, delta)

func _organ_hit(organ: Organ) -> void:
	if organ.hp > 0.0:
		return
	if kind == Kind.CATAPULT and organ.zone == Zone.TAIL:
		_rock.hide()
		if String(state).begins_with("catapult_"):
			state = &"front"
	elif organ.zone == Zone.QUILL:
		_quills_disabled = true
		if state == &"shooter_aim":
			state = _march_state
		_action_left = 0.0

func _move(delta: float) -> void:
	_cooldown = maxf(0.0, _cooldown - delta)
	if is_tank() or (state == &"incoming" and (kind != Kind.SHOOTER or global_position.z > 119.0)) or (kind == Kind.CATAPULT and _tail_disabled) or _quills_disabled:
		super._move(delta)
		return
	_action_left = maxf(0.0, _action_left - delta)
	match kind:
		Kind.RAM:
			if _engage_player(delta):
				_target = null
			else:
				_move_ram(delta)
		Kind.CATAPULT:
			_move_catapult(delta)
		Kind.SHOOTER:
			_move_shooter(delta)

func _move_ram(delta: float) -> void:
	if not _valid_target(_target):
		var breached: bool = is_instance_valid(_target) and _target == _game.outer_gate and _target.hp <= 0.0
		_target = _game.nearest_building(hit_point(), true, true)
		if breached and _game.gate.hp > 0.0:
			_target = _game.gate
		elif absf(global_position.x) < 1.2:
			for entry: AsterStructure in _game.entry_gates:
				if global_position.z >= entry.global_position.z - .12 and entry.hp > 0.0:
					_target = entry
					break
		state = &"ram_approach"
		if _target == null:
			_stop(delta)
			return
	var contact := _ram_contact()
	var offset := AsterArt.horizontal(contact - global_position)
	var distance := offset.length()
	var reachable := absf(contact.y - hit_point().y) < 0.88
	match state:
		&"ram_retreat":
			if distance >= RAM_BACKUP or not reachable or _action_left <= 0.0:
				state = &"ram_windup"
				_action_left = RAM_WINDUP
			else:
				_walk(global_position - offset.normalized() * RAM_BACKUP, delta)
				_turn(offset, delta)
		&"ram_windup":
			_stop(delta)
			_turn(offset, delta)
			if _action_left <= 0.0:
				_charge_direction = offset.normalized()
				_charge_speed = _speed
				state = &"ram_charge"
				_action_left = 1.35
		&"ram_charge":
			if reachable and distance <= 1.53 and _clear_ram_contact(contact):
				_target.damage(_power, _balance.ram_penetration)
				_game.dust.impact(contact)
				_strike_left = STRIKE_TIME
				_stop(delta)
				_ram_retreat()
			elif _action_left <= 0.0 or not reachable:
				_ram_retreat()
			else:
				_charge_speed = move_toward(_charge_speed, _balance.ram_charge_speed * _leg_speed_factor(), delta * 11.0)
				var fall := 0.0 if is_on_floor() else velocity.y - 18.0 * delta
				velocity = Vector3(_charge_direction.x * _charge_speed, fall, _charge_direction.z * _charge_speed)
				move_and_slide()
		_:
			if reachable and distance <= RAM_BACKUP and _clear_ram_contact(contact):
				state = &"ram_windup"
				_action_left = RAM_WINDUP
				_stop(delta)
			else:
				var waypoint := _ram_waypoint(contact)
				_walk(waypoint, delta)

func _ram_retreat() -> void:
	state = &"ram_retreat"
	_action_left = 1.45

func _ram_contact() -> Vector3:
	var section := _target as AsterStructure
	if section != null and not section.authored_section.is_empty():
		if section.is_core:
			return section.closest_point(hit_point())
		var at := section.global_position + Vector3.UP * (hit_point().y - global_position.y)
		var face := AsterArt.ray(get_world_3d(), at + section.outward * 2.8,
			at - section.outward * 2.2, AsterArt.SOLID)
		if not face.is_empty() and AsterArt.hit_target(face.collider) == section:
			return face.position
		return at
	if section != null and not section.is_core:
		var local := section.to_local(hit_point())
		var outside := local.z >= (0.0 if section.is_gate else AsterStructure.WALL_CENTER)
		var height := clampf(local.y, .64, section.ceiling - .60) if section.is_gate else .74
		if section.is_gate and section.gate_open:
			return section.to_global(Vector3(1.74 if local.x >= 0.0 else -1.74, height, 0.53 if outside else -0.53))
		var face := AsterStructure.GATE_PANEL_DEPTH * 0.5 if section.is_gate else AsterStructure.OUTER_FACE
		var depth := AsterStructure.GATE_PANEL_DEPTH if section.is_gate else AsterStructure.WALL_DEPTH
		var contact := section.to_global(Vector3(clampf(local.x, -1.03, 1.03), height, face if outside else face - depth))
		contact.x = clampf(contact.x, -AsterTerrain.FLANK_PASS_X, AsterTerrain.FLANK_PASS_X)
		return contact
	return _target.closest_point(hit_point())

func _clear_ram_contact(contact: Vector3) -> bool:
	var hit := AsterArt.ray(get_world_3d(), hit_point(), contact, AsterArt.SOLID)
	return hit.is_empty() or AsterArt.hit_target(hit.collider) == _target

func _ram_waypoint(contact: Vector3) -> Vector3:
	var at := global_position
	var outside := at.z > AsterTerrain.FRONT_Z + 0.18
	if _target is AsterStructure and _target.is_gate and at.z >= _target.global_position.z - .20:
		return Vector3(clampf(contact.x, -1.0, 1.0), contact.y, contact.z)
	if _target is AsterStructure and not _target.authored_section.is_empty() and not _target.is_core:
		return contact + _target.outward * .42
	if _target is AsterStructure and not _target.is_core and absf(at.x - contact.x) > 0.44:
		var lane := contact.z + (1.96 if contact.z >= _target.global_position.z else -1.96)
		return Vector3(at.x if absf(lane - at.z) > 0.25 and absf(at.z - contact.z) < 1.70 else contact.x, at.y, lane)
	var needs_ramp := _target is AsterTurret and contact.y > 2.4 and at.y < 2.75
	var other_side := outside and (contact.z < AsterTerrain.FRONT_Z - 0.45 or needs_ramp)
	if other_side and not (_target is AsterStructure and not _target.is_core):
		var entry: AsterStructure
		var best := INF
		for section: AsterStructure in _game.walls:
			if section.blocking or section.is_outwork:
				continue
			var cost := absf(section.global_position.x - at.x) + absf(section.global_position.x - contact.x)
			if cost < best:
				entry = section
				best = cost
		if entry != null:
			var mouth := entry.global_position + Vector3.BACK * 1.1
			if absf(at.x - mouth.x) > 0.36 and at.z > mouth.z - 0.55:
				return mouth
			return entry.global_position + Vector3.FORWARD * AsterStructure.INSIDE_CLEARANCE
	if needs_ramp:
		var ramp: AsterStructure
		var best := INF
		for mount: AsterTurret in _game.turrets:
			if not mount.direct_ramp or not mount.wall.blocking:
				continue
			var cost := absf(mount.global_position.x - contact.x)
			if cost < best:
				ramp = mount.wall
				best = cost
		if ramp != null:
			var foot := AsterTerrain.ramp_point(ramp, AsterTerrain.RAMP_START + 0.12)
			if absf(foot.x - at.x) > 0.32 or at.z < foot.z - 0.22:
				return foot
			return AsterTerrain.ramp_point(ramp, AsterTerrain.LANDING_EDGE - 0.4)
	return contact

func _move_catapult(delta: float) -> void:
	var preferred: Node3D = _game.player if _player_visible else null
	if preferred == null and _player_search_left > 0.0 and _engage_player(delta):
		return
	if not _valid_target(_target) or (preferred != null and _target != preferred) or (_target is AsterPlayer and preferred == null):
		_target = preferred if preferred != null else _game.nearest_building(hit_point())
		_cover = Vector3.INF
		_firing_position = Vector3.INF
		_rock.hide()
		state = &"catapult_search"
	if not _valid_target(_target):
		_stop(delta)
		return
	var aim: Vector3 = _target.global_position + Vector3.UP * 0.9
	match state:
		&"catapult_dig", &"catapult_throw":
			_catapult_attack(aim, delta)
		&"catapult_retreat":
			if _cover.is_finite() and AsterArt.horizontal(_cover - global_position).length_squared() > 0.24:
				_walk(_cover, delta)
			else:
				_stop(delta)
				if _cooldown <= 0.0:
					state = &"catapult_advance"
		&"catapult_advance":
			if AsterArt.horizontal(_firing_position - global_position).length_squared() > 0.36:
				_walk(_firing_position, delta)
			elif _arc_clear(_estimated_release(global_position, aim), aim):
				state = &"catapult_dig"
				_action_left = DIG_TIME
				_stop(delta)
			else:
				state = &"catapult_search"
		_:
			var distance := AsterArt.horizontal(global_position - aim).length()
			if distance < _balance.catapult_range + 10.0 and _find_firing_position(aim):
				state = &"catapult_retreat" if _cover.is_finite() and AsterArt.horizontal(_cover - global_position).length_squared() > 0.24 else &"catapult_advance"
			else:
				var lane := Vector3(clampf(aim.x, -12.0, 12.0), 0, maxf(AsterTerrain.FRONT_APPROACH_Z + 3.0, aim.z + 7.0))
				_walk(AsterTerrain.front_waypoint(global_position, lane, _formation_offset.y), delta)

func _catapult_attack(aim: Vector3, delta: float) -> void:
	_stop(delta)
	var direction := AsterArt.horizontal(aim - global_position)
	_turn(direction, delta)
	if state == &"catapult_dig":
		if _action_left <= DIG_TIME * 0.58 and not _rock.visible:
			_rock.show()
			_game.dust.impact(to_global(Vector3(0.39, 0.07, -1.02)))
		if _action_left <= 0.0:
			state = &"catapult_throw"
			_action_left = THROW_TIME
		return
	if _action_left <= 0.0:
		var from := _scoop_socket.global_position
		if _arc_clear(from, aim):
			_game.throw_rock(from, aim, self)
			_cooldown = _balance.catapult_period
			state = &"catapult_retreat"
		else:
			state = &"catapult_search"
		_rock.hide()

func _find_firing_position(aim: Vector3) -> bool:
	if _cooldown > 0.0:
		return false
	_cooldown = 0.65
	var at := global_position
	var toward := AsterArt.horizontal(aim - at).normalized()
	if toward.is_zero_approx():
		toward = -global_basis.z
	var side := toward.cross(Vector3.UP)
	var fallback := Vector3.INF
	for offset: Vector3 in [Vector3.ZERO, side * 2.1, -side * 2.1, side * 4.6, -side * 4.6, toward * 3.2, -toward * 2.5, side * 7.5, -side * 7.5]:
		var candidate := at + offset
		candidate.y = AsterTerrain.surface_height(candidate.x, candidate.z)
		if AsterArt.horizontal(aim - candidate).length() > _balance.catapult_range or not _arc_clear(_estimated_release(candidate, aim), aim):
			continue
		if not _walk_clear(at, candidate):
			continue
		if not fallback.is_finite():
			fallback = candidate
		if _screened_from(candidate, aim):
			continue
		for step: Vector3 in [-toward * 3.4, side * 3.2, -side * 3.2, -toward * 5.2 + side * 2.2, -toward * 5.2 - side * 2.2]:
			var hideout := candidate + step
			hideout.y = AsterTerrain.surface_height(hideout.x, hideout.z)
			if _walk_clear(at, hideout) and _walk_clear(hideout, candidate) and _screened_from(hideout, aim):
				_cover = hideout
				_firing_position = candidate
				return true
	if fallback.is_finite() and AsterArt.horizontal(aim - at).length() < _balance.catapult_range - 2.5:
		_cover = Vector3.INF
		_firing_position = fallback
		return true
	return false

func _walk_clear(from: Vector3, to: Vector3) -> bool:
	return from.distance_squared_to(to) < 0.04 or AsterArt.ray(get_world_3d(), from + Vector3.UP * 0.63, to + Vector3.UP * 0.63, AsterArt.SOLID).is_empty()

func _screened_from(point: Vector3, aim: Vector3) -> bool:
	var hit := AsterArt.ray(get_world_3d(), point + Vector3.UP * 0.76, aim, AsterArt.SOLID)
	return not hit.is_empty() and AsterArt.hit_target(hit.collider) != _target

func _estimated_release(point: Vector3, aim: Vector3) -> Vector3:
	return point + Vector3.UP * 1.72 - AsterArt.horizontal(aim - point).normalized() * 1.34

func _arc_clear(from: Vector3, aim: Vector3) -> bool:
	var duration := AsterBugProjectile.flight_time(from, aim)
	var launch := AsterBugProjectile.rock_velocity(from, aim, duration)
	var last := from
	for index in range(1, 9):
		var time := duration * index / 8.0
		var next := from + launch * time + Vector3.DOWN * (AsterBugProjectile.GRAVITY * time * time * 0.5)
		var hit := AsterArt.ray(get_world_3d(), last, next, AsterArt.SOLID | AsterArt.ACCESS)
		if not hit.is_empty():
			return AsterArt.hit_target(hit.collider) == _target
		last = next
	return true

func player_sight_range() -> float:
	return _balance.shooter_sight if kind == Kind.SHOOTER else super.player_sight_range()

func _move_shooter(delta: float) -> void:
	if state == &"shooter_aim":
		var wants_player := _player_search_left > 0.0
		if not _valid_target(_target) or not _in_shooting_range(_target) or (wants_player and not _target is AsterPlayer) \
			or (_target is AsterPlayer and not _player_visible):
			_finish_quill_burst()
			return
		_stop(delta)
		var point := _shot_target(_target)
		_turn(AsterArt.horizontal(point - global_position), delta)
		if _action_left <= 0.0:
			var from := _quill_origin()
			if _target is AsterPlayer or _target is AsterEngineer or _target is AsterAmmoDrone:
				point += _target.velocity * (from.distance_to(point) / AsterBugProjectile.QUILL_SPEED * 0.70)
			_game.fire_quill(from, point, self)
			_strike_left = STRIKE_TIME
			_quills_left -= 1
			if _quills_left > 0:
				_action_left = _balance.shooter_burst_gap
			else:
				_finish_quill_burst()
		return
	if _cooldown <= 0.0 and state in [&"incoming", &"front", &"approach", &"inside"]:
		var enemy := _shooter_victim()
		if enemy != null:
			_target = enemy
			_march_state = state
			state = &"shooter_aim"
			_action_left = SHOOT_WINDUP
			_quills_left = _balance.shooter_burst
			return
		_cooldown = 0.18
	super._move(delta)

func _finish_quill_burst() -> void:
	state = _march_state
	_action_left = 0.0
	_cooldown = _balance.shooter_period if _quills_left < _balance.shooter_burst else 0.18
	_quills_left = 0

func _shooter_victim() -> Node3D:
	if _player_search_left > 0.0:
		var player: AsterPlayer = _game.player
		return player if _player_visible and _in_shooting_range(player) else null
	var nearest := _balance.shooter_range ** 2
	var selected: Node3D
	var center := hit_point()
	var origin := _quill_origin()
	# Keep the original iteration order, including ties at the same distance.
	for group: Array in [_game.walls, _game.turrets, _game.active_sites, _game.engineering.robots, [_game.core]]:
		for building: Node3D in group:
			if not _valid_target(building) or (building is AsterStructure and building.is_gate and not building.blocking):
				continue
			var point := _shot_target(building)
			var distance := center.distance_squared_to(point)
			if distance < nearest and _can_reach_point(building, point, origin):
				nearest = distance
				selected = building
	return selected

func _quill_origin() -> Vector3:
	return to_global(Vector3(0.10 if _quills_left % 2 == 0 else -0.10, 0.78, -0.34))

func _shot_target(enemy: Node3D) -> Vector3:
	if enemy is AsterPlayer:
		return enemy.global_position + Vector3.UP * 0.86
	if enemy is AsterTurret or enemy is AsterEngineer or enemy is AsterAmmoDrone or enemy is AsterTurretSite:
		return enemy.attack_position()
	return enemy.closest_point(global_position + Vector3.UP * 0.87)

func _in_shooting_range(enemy: Node3D) -> bool:
	if enemy == null:
		return false
	return _can_reach_point(enemy, _shot_target(enemy), _quill_origin())

func _can_reach_point(enemy: Node3D, point: Vector3, origin: Vector3) -> bool:
	var distance := origin.distance_to(point)
	if not (distance > 2.0 and distance <= _balance.shooter_range):
		return false
	var hit := AsterArt.ray(get_world_3d(), origin, point, AsterArt.SOLID | AsterArt.ACCESS)
	return hit.is_empty() or AsterArt.hit_target(hit.collider) == enemy

# A destroyed drone can be freed between acquiring it and firing.
# Accept the stale reference long enough to reject it with is_instance_valid.
func _valid_target(target: Variant) -> bool:
	return is_instance_valid(target) and target.hp > 0.0 and not (target is AsterTurret and target.rebuilding)

func _update_pose(delta: float) -> void:
	super._update_pose(delta)
	if not _limb_meshes.is_empty():
		var eye: Vector3 = _game.player.eye.global_position
		var distance := LIMB_SHADOW_DISTANCE + (0.75 if _limb_shadows else -0.75)
		var shadowed := eye.distance_squared_to(global_position) <= distance * distance
		if shadowed != _limb_shadows:
			_limb_shadows = shadowed
			for limb in _limb_meshes:
				limb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadowed else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	match kind:
		Kind.TANK, Kind.SUPER_TANK:
			_look.rotation.z *= 0.57
			_look.position.y *= 0.55
		Kind.RAM:
			var leaning := 0.20 if state == &"ram_charge" else (-0.13 if state == &"ram_windup" else 0.0)
			_look.rotation.x += leaning
		Kind.CATAPULT:
			if state == &"catapult_dig":
				var progress := 1.0 - _action_left / DIG_TIME
				_tail.rotation.x = lerpf(0.12, 0.96, sin(progress * PI))
				_tail.rotation.y = sin(progress * PI) * 0.33
				_sting.rotation.x = -0.63
				_legs[0].rotation.x += sin(_action_left * 23.0) * 0.37
				_legs[3].rotation.x -= sin(_action_left * 23.0) * 0.37
				var scoop := _look.to_local(_scoop_socket.global_position)
				var side := Vector3(0.69, 0.29, 0.41)
				_rock.position = Vector3(0.39, 0.02, -1.02).lerp(side, smoothstep(0.42, 0.74, progress))
				_rock.position = _rock.position.lerp(scoop, smoothstep(0.72, 1.0, progress))
			elif state == &"catapult_throw":
				var load_up := 1.0 - _action_left / THROW_TIME
				_tail.rotation.x = lerpf(0.39, -0.83, load_up * load_up)
				_sting.rotation.x = lerpf(-0.30, -0.53, load_up)
				_rock.position = _look.to_local(_scoop_socket.global_position)
		Kind.SHOOTER:
			var braced := state == &"shooter_aim"
			_quills.rotation.x = -0.42 * (1.0 - _action_left / SHOOT_WINDUP) if braced else _strike_left * 0.72
			_look.rotation.x += (-0.19 if braced else 0.0) + _strike_left * 0.31
