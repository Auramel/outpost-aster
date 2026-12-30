class_name AsterSpecialBug
extends AsterBug

const Roles := preload("res://scripts/legacy_roles.gd")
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

var enraged := false
var _guard: AsterBug
var _guard_gun: AsterTurret
var _scan_left := 0.
var _throw_left := 0.
var _throw_target := Vector3.INF
var _throw_disabled := false
var _target: Node3D
var _burrow_spent := false
var _last_plume := Vector3.INF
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
var _launcher: Node3D
var _prow: Node3D
var _hammers: Array[Node3D] = []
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
		_set_sand_capsule(body)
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
		_launcher = _hinge(_look, Vector3(0, .78, -.34))
		_quills = _new_part(_launcher, &"Quills", &"shooter_quills", Vector3.ZERO, Vector3.ONE, true, &"shooter_quills")
		_register_organ(Zone.QUILL, _balance.quill_organ_hp, [_quills])
		return
	var shell_parts: Dictionary = {Kind.TANK: &"tank_shell", Kind.SUPER_TANK: &"tank_shell", Kind.RAM: &"ram_shell", Kind.CATAPULT: &"catapult_shell"}
	_shell = _new_part(_look, &"Body", shell_parts[kind])
	if kind == Kind.RAM:
		_prow = _hinge(_look, Vector3(0, .641, -.38))
		_new_part(_prow, &"Prow", &"ram_prow")
	_build_jaws(_prow)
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
			if kind == Kind.SUPER_TANK and index == 0:
				var wrist := _hinge(joint, Vector3(.723 * side, .086, -.661))
				var mallet := _new_part(wrist, &"Hammer", &"crusher_mallet",
					Vector3.ZERO, Vector3(side, 1, 1), true, part)
				_limb_meshes.append(mallet)
				_hammers.append(wrist)
				_register_organ(Zone.LEG, leg_strength, [limb, mallet])
			else:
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
		_rock = _new_part(_look, &"Rock", &"bug_rock", Vector3.ZERO, Vector3.ONE * AsterBugProjectile.ROCK_SCALE)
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
	_set_sand_capsule(_tank_body)
	if in_cave:
		_sand_capsule = Vector4.ZERO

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
	if not is_tank() and kind != Kind.RAM:
		super._turn(direction, delta)
		return
	if direction.length_squared() <= .0001:
		return
	var rate := 10. if kind == Kind.RAM else (4. if _tank_in_cave else 2.)
	var angles := rotation
	var yaw := rotate_toward(angles.y, atan2(-direction.x, -direction.z), rate * delta)
	# Decomposing and preserving scale on thousands of yaw writes can
	# grow a longitudinal capsule past the support solver's tolerance.
	# Rebuild only a unit, upright physics root. The rig has its own scale.
	if state == &"incoming" and angles.x == 0. and angles.z == 0. and scale.is_equal_approx(Vector3.ONE):
		basis = Basis(Vector3.UP, yaw)
	else:
		rotation.y = yaw

func _organ_hit(organ: Organ) -> void:
	if organ.hp > 0.0:
		return
	if kind == Kind.SUPER_TANK and organ.zone == Zone.LEG and organ.visuals.size() > 1:
		_throw_disabled = true
		_cancel_throw()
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
	_scan_left -= delta
	if kind == Kind.SUPER_TANK:
		_crush(delta)
		if _throw_left > 0.:
			return
	elif kind == Kind.TANK and _scan_left <= 0.:
		_screen_swarm()
	elif kind == Kind.CATAPULT and state == &"incoming" and global_position.z < Roles.DUEL_RANGE + 32. and _scan_left <= 0.:
		_scan_left = .45
		if _battery() != null:
			state = &"front"
	if kind == Kind.RAM and not _burrow_spent and _burrow(delta):
		return
	if is_tank() or (state == &"incoming" and (kind != Kind.SHOOTER or (not _player_visible and global_position.z > 119.0))) or (kind == Kind.CATAPULT and _tail_disabled) or _quills_disabled:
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

func _screen_swarm() -> void:
	_scan_left = .32
	_guard = null
	_guard_gun = null
	if state not in [&"incoming", &"front"] or global_position.z > 130. or global_position.z < 30.:
		return
	var director: AsterAssault = _game.assault
	var best := Roles.GUARD_RANGE ** 2
	for other: AsterBug in director._nearby(director._cell(global_position + Vector3.BACK * 2.)):
		if not is_instance_valid(other) or other.kind not in [Kind.GROUND, Kind.SHOOTER] or not other.is_ground_target():
			continue
		var distance := global_position.distance_squared_to(other.global_position)
		if other.global_position.z > global_position.z and distance < best:
			_guard = other
			best = distance
	if not _guard:
		return
	best = INF
	for gun: AsterTurret in _game.turrets:
		if gun.tuning.type not in [AsterTurretTuning.Type.THRESHER, AsterTurretTuning.Type.STINGER] or not _valid_target(gun):
			continue
		var distance := gun.global_position.distance_squared_to(_guard.global_position)
		if distance <= gun.detection_range() ** 2 and distance < best:
			_guard_gun = gun
			best = distance

func _walk(point: Vector3, delta: float, arrival_squared := 0.0, march := 1.0) -> bool:
	# Cross the firing line using the actual armoured shell. No damage aura.
	if kind == Kind.TANK and state in [&"front", &"incoming"] and is_instance_valid(_guard) \
			and _guard.is_ground_target() and _valid_target(_guard_gun) and point.z < global_position.z - 5.:
		var behind := _guard.global_position
		var line := AsterArt.horizontal(_guard_gun.global_position - behind).normalized()
		var screen := behind + line * Roles.GUARD_OFFSET
		var lateral := clampf(screen.x - global_position.x, -1.6, 1.6)
		point = Vector3(global_position.x + lateral, point.y, global_position.z - 2.)
	return super._walk(point, delta, arrival_squared, march)

func _crush(delta: float) -> void:
	if not enraged and hp <= max_hp * Roles.RAGE_HP:
		enraged = true
		_speed *= Roles.RAGE_SPEED
		_power *= Roles.RAGE_POWER
		_game.dust.impact(global_position)
	if _entry_index < _confined_entry_points and state == &"incoming":
		return
	if _scan_left <= 0.:
		_scan_left = Roles.PUSH_PERIOD
		_push_swarm()
	if _throw_disabled:
		return
	if _throw_left > 0.:
		_stop(delta)
		_turn(AsterArt.horizontal(_throw_target - global_position), delta)
		_throw_left = maxf(0., _throw_left - delta)
		if _throw_left <= 0.:
			var release := _rock.global_position
			if _valid_target(_target) and _arc_clear(release, _throw_target):
				_game.throw_rock(release, _throw_target, self)
				_strike_left = STRIKE_TIME
			_cooldown = _balance.catapult_period
			_cancel_throw()
		return
	if _cooldown > 0. or _attack_target != null or state not in [&"incoming", &"front"] or global_position.z > Roles.THROW_MAX + 32.:
		return
	_cooldown = .45
	_target = _choose_wall()
	if not _valid_target(_target) or not _target.blocking:
		return
	var aim := (_target as AsterStructure).closest_point(hit_point())
	var distance := AsterArt.horizontal(aim - global_position).length()
	if distance < Roles.THROW_MIN or distance > Roles.THROW_MAX:
		return
	if not _rock:
		_rock = AsterFaunaModels.attach(Kind.CATAPULT, _look, &"Rock", &"crusher_rock", Vector3.ZERO,
			Vector3.ONE * (AsterBugProjectile.ROCK_SCALE / _tank_scale))
	_rock.position = Vector3(0, .34, -1.45)
	_rock.show()
	_throw_left = Roles.THROW_WINDUP
	_throw_target = aim
	_stop(delta)

func _cancel_throw() -> void:
	_throw_left = 0.
	_throw_target = Vector3.INF
	if _rock:
		_rock.hide()

func _on_death() -> void:
	if _rock:
		_cancel_throw()
	super._on_death()

func _push_swarm() -> void:
	var director: AsterAssault = _game.assault
	var forward := -global_basis.z
	var center := global_position + forward * 1.4
	for other: AsterBug in director._nearby(director._cell(center)):
		if not is_instance_valid(other) or other.kind not in [Kind.GROUND, Kind.RAM, Kind.SHOOTER, Kind.CATAPULT] or not other.is_ground_target():
			continue
		var offset := other.global_position - global_position
		if absf(offset.y) > 1.6 or offset.dot(forward) < 0. or offset.length_squared() >= Roles.PUSH_RADIUS ** 2:
			continue
		var side := global_basis.x if offset.dot(global_basis.x) >= 0. else -global_basis.x
		other.move_and_collide(side * Roles.PUSH_SPEED * Roles.PUSH_PERIOD)

func _battery() -> AsterTurret:
	var selected: AsterTurret
	var best := Roles.DUEL_RANGE ** 2
	for gun: AsterTurret in _game.turrets:
		if gun.tuning.type != AsterTurretTuning.Type.BULBA or not _valid_target(gun):
			continue
		var distance := global_position.distance_squared_to(gun.global_position)
		if distance <= best:
			selected = gun
			best = distance
	return selected

func _throw_range() -> float:
	return Roles.DUEL_RANGE if _target is AsterTurret and _target.tuning.type == AsterTurretTuning.Type.BULBA else _balance.catapult_range

func _burrow(delta: float) -> bool:
	var at := global_position
	var exit_z := AsterTerrain.FLANK_PASS_Z + 1.
	if state != &"dig" and state != &"burrowing":
		if state not in [&"incoming", &"front", &"ram_approach"]:
			return false
		if at.z <= exit_z:
			_burrow_spent = true
			return false
		if at.z > AsterTerrain.FLANK_PASS_Z + _balance.ram_burrow_length:
			return false
		sync_joints()
		_target = null
		state = &"dig"
		_action_left = _balance.ram_dig_time
		_game.dust.artillery(at, 1.4)
	if state == &"dig":
		_stop(delta)
		_action_left = maxf(0., _action_left - delta)
		if _action_left > 0.:
			return true
		state = &"burrowing"
		_forget_spacing()
		collision_layer = 0
		_direct_area.collision_layer = 0
		_look.hide()
		velocity = Vector3.ZERO
	var goal := Vector3(clampf(at.x, -25., 25.), at.y, exit_z)
	var next := at.move_toward(goal, _speed * _balance.ram_burrow_factor * delta)
	next.y = AsterTerrain.surface_height(next.x, next.z) + .04
	global_position = next
	if _last_plume.distance_squared_to(next) > .72:
		_game.dust.impact(next)
		_game.dust.history.mark(next, .72)
		_last_plume = next
	if next.z <= exit_z + .05:
		_burrow_spent = true
		_look.show()
		collision_layer = AsterArt.ENEMY
		_direct_area.collision_layer = AsterArt.BUG_ORGAN
		state = &"front"
		_game.dust.artillery(next, 2.3)
	return true

func _move_ram(delta: float) -> void:
	if not _valid_target(_target):
		_target = null
		for entry: AsterStructure in _game.entry_gates:
			if global_position.z >= entry.global_position.z - .12 and entry.hp > 0.:
				_target = entry
				break
		if _target == null:
			_target = _game.nearest_building(hit_point(), true, true)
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
		if absf(at.x) > 1.1:
			var muster := AsterCanyonFortress.perimeter_depth(at.x) + 3.
			return Vector3(0., at.y, maxf(muster, AsterTerrain.FLANK_PASS_Z))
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
	if preferred == null and _player_search_left <= 0.:
		if _valid_target(_target) and _target is AsterTurret and _target.tuning.type == AsterTurretTuning.Type.BULBA:
			preferred = _target
		elif _scan_left <= 0. or not _valid_target(_target):
			preferred = _battery()
			_scan_left = .45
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
	var aim: Vector3 = _target.attack_position() if _target is AsterTurret else _target.global_position + Vector3.UP * 0.9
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
			if distance < _throw_range() + 10.0 and _find_firing_position(aim):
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
		sync_joints()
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
		if AsterArt.horizontal(aim - candidate).length() > _throw_range() or not _arc_clear(_estimated_release(candidate, aim), aim):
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
	if fallback.is_finite() and AsterArt.horizontal(aim - at).length() < _throw_range() - 2.5:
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
	if _cooldown > 0.0 and _player_visible and state in [&"incoming", &"front", &"approach", &"inside"] and _in_shooting_range(_game.player):
		_stop(delta)
		_turn(AsterArt.horizontal(_game.player.global_position - global_position), delta)
		return
	if _cooldown <= 0.0 and (state == &"incoming" or state == &"front" or state == &"approach" or state == &"inside"):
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

func _can_plant() -> bool:
	if not super._can_plant() or (_strike_left > 0. and not _melee_strike):
		return false
	match kind:
		Kind.RAM: return state != &"dig" and state != &"burrowing" and state != &"ram_windup" and state != &"ram_charge"
		Kind.SHOOTER: return state != &"shooter_aim"
		Kind.CATAPULT: return state != &"catapult_dig" and state != &"catapult_throw"
		Kind.TANK: return not (is_instance_valid(_guard) and is_instance_valid(_guard_gun))
		Kind.SUPER_TANK: return not enraged and _throw_left <= 0.
	return true

func _write_support() -> void:
	super._write_support()
	match kind:
		Kind.RAM: _prow.quaternion = _pose_clip.rotation_track_interpolate(10, _pose_time)
		Kind.SHOOTER: _launcher.quaternion = _pose_clip.rotation_track_interpolate(12, _pose_time)
		Kind.SUPER_TANK:
			for i in 2:
				_hammers[i].quaternion = _pose_clip.rotation_track_interpolate(10 + i, _pose_time)

func _physics_process(delta: float) -> void:
	# Leave preview/manual pose calls, small groups and death falls eager.
	_defer_support = kind != Kind.SHOOTER and hp > 0. and _spacing_slot >= 0 \
		and _game.assault._dense_march and is_physics_processing() and Engine.is_in_physics_frame()
	super._physics_process(delta)
	_defer_support = false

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
	if _pose_clip != null:
		return
	_role_pose(delta, is_instance_valid(_guard) and is_instance_valid(_guard_gun))

# Also sampled on the detached reference rig. The scoop socket is a child
# of the sting, so its local transform needs no scene or physics queries.
func _role_pose(delta: float, guarding: bool) -> void:
	match kind:
		Kind.TANK, Kind.SUPER_TANK:
			_look.rotation.z *= 0.57
			_look.position.y *= 0.55
			if kind == Kind.TANK and guarding:
				_look.rotation.x -= .10
			if kind == Kind.SUPER_TANK:
				# Wrist flexion follows the current melee animation. No separate attack timer.
				var windup := smoothstep(0.0, 1.0, 1.0 - _windup_left / WINDUP_TIME) if _attack_target != null else 0.0
				var strike := smoothstep(0.0, 1.0, _strike_left / STRIKE_TIME)
				if enraged:
					_look.rotation.x -= .13
					_pose_jaws(1., strike)
				if _throw_left > 0.:
					var progress := 1. - _throw_left / Roles.THROW_WINDUP
					windup = smoothstep(.08, .73, progress)
					_rock.position = Vector3(0., .34 + 1.65 * windup, -1.45 - .62 * smoothstep(.73, 1., progress))
					_look.rotation.x += .13 * windup
				# Long distal segments need a shallower follow-through than the short claws.
				_look.rotation.x += .20 * strike
				var phase_sine := sin(_phase)
				var step := .079 if velocity.length_squared() > .3 else .014
				for i in _hammers.size():
					var side := -1.0 if i == 0 else 1.0
					var shoulder := _legs[i * 3]
					var swing := maxf(0.0, -side * phase_sine)
					shoulder.rotation.x = -.003 + (.59 + .22 * swing) * windup + .04 * strike + step * swing
					_hammers[i].rotation = Vector3(.27 * windup + .097 * strike + step * swing * .47,
						side * (-.13 + .24 * windup), 0)
		Kind.RAM:
			if state == &"dig":
				var progress := 1. - _action_left / _balance.ram_dig_time
				_look.rotation.x -= .38 * sin(progress * PI)
				_look.position.y -= .94 * smoothstep(.3, 1., progress)
				return
			var bracing := state == &"ram_windup"
			var charge := state == &"ram_charge"
			var lower := -.116 if charge else (-.09 if bracing else .026)
			_prow.rotation.x = move_toward(_prow.rotation.x, lower, 1.42 * delta)
			_look.rotation.x += .04 if charge else (-.034 if bracing else 0.0)
		Kind.CATAPULT:
			if state == &"catapult_dig":
				var progress := 1.0 - _action_left / DIG_TIME
				var lift := sin(progress * PI)
				_tail.rotation = Vector3(lerpf(0.12, 0.96, lift), lift * 0.33, _tail.rotation.z)
				_sting.rotation = Vector3(-0.63, 0, 0)
				var dig := sin(_action_left * 23.0) * 0.37
				_legs[0].rotation.x += dig
				_legs[3].rotation.x -= dig
				var scoop := _tail.transform * _sting.transform * _scoop_socket.position
				var side := Vector3(0.69, 0.29, 0.41)
				var pickup := Vector3(0.39, 0.02, -1.02).lerp(side, smoothstep(0.42, 0.74, progress))
				_rock.position = pickup.lerp(scoop, smoothstep(0.72, 1.0, progress))
			elif state == &"catapult_throw":
				var load_up := 1.0 - _action_left / THROW_TIME
				_tail.rotation.x = lerpf(0.39, -0.83, load_up * load_up)
				_sting.rotation = Vector3(lerpf(-0.30, -0.53, load_up), 0, 0)
				_rock.position = _tail.transform * _sting.transform * _scoop_socket.position
		Kind.SHOOTER:
			var braced := state == &"shooter_aim"
			var tension := smoothstep(0.0, 1.0, 1.0 - _action_left / SHOOT_WINDUP) if braced else 0.0
			_launcher.rotation = Vector3(-.52 * tension + _strike_left * .72, 0, 0)
			_look.rotation.x += (-0.19 if braced else 0.0) + _strike_left * 0.31
