class_name AsterFlyingBug
extends AsterBug

const Roles := preload("res://scripts/legacy_roles.gd")
const LAUNCH_SPEED_FACTOR := 0.62
const FLIGHT_HEIGHT := 4.8
const DESCENT_SPEED := 6.4
const DIVE_RANGE := 6.0
const DIVE_REACH := 1.42
const DIVE_TIME := 2.2
const RECOVERY_TIME := 1.2
const COVER := AsterArt.SOLID | AsterArt.ACCESS

var air_drift := Vector3.ZERO
var _orbit_angle := 0.0
var _wings: Array[Node3D] = []
var _flight_legs: Array[Node3D] = []
var _flight_left := 0.0
var _recovery_point := Vector3.ZERO
var _turn_side := 1.0
var _victim: Node3D
var _base_victim: Node3D
var _base_scan_left := 0.0
var _nest_top := Vector3.ZERO
var _launch_wait := 0.0
var horde_lane := 0.0
var _body_hitbox: CollisionShape3D
var _wing_speed_factor := 1.0
var _wing_yaw := 0.0
var _wing_bank := 0.0
var _wing_tuck := 0.0
var _needle: Node3D
var _needle_spent := false
var _flight_tick := false
var _pending_flight := false
var _flight_swing := 0.
var _flight_strike := 0.

var gate_reached := false
var _formation_path := PackedVector3Array()
var _formation_ticks := PackedInt32Array()
var _formation_end := 0
var _formation_step := 0
var _formation_leg := 1
var _sidestep := Vector2.ZERO

func start_formation(path: PackedVector3Array, ticks: PackedInt32Array, end: int) -> void:
	_formation_path = path
	_formation_ticks = ticks
	_formation_end = end
	_formation_step = 0
	_formation_leg = 1
	_sidestep = Vector2.ZERO
	gate_reached = false
	state = &"launch"
	_nest_top = path[2]
	_launch_wait = float(ticks[1]) * Engine.time_scale / Engine.physics_ticks_per_second

func _formation(delta: float) -> bool:
	if _formation_end == 0:
		return false
	var trial := _formation_end == _formation_path.size() - 1
	if _wing_speed_factor < 1. or (not trial and _player_visible and state != &"launch"):
		_formation_end = 0
		return false
	_formation_step += 1
	var leg := _formation_leg
	var from := _formation_ticks[leg - 1]
	var until := _formation_ticks[leg]
	if leg == 1:
		_launch_wait = maxf(0., _launch_wait - delta)
	else:
		var ratio := float(_formation_step - from) / (until - from)
		var point := _formation_path[leg - 1].lerp(_formation_path[leg], ratio)
		if leg > 2:
			# The local separation field can steer across the front or bank
			# above another actor. It cannot change the forward clock.
			var steer := Vector2(air_drift.x, air_drift.z * .6).limit_length(2.4)
			var left := (_formation_ticks[_formation_end] - _formation_step) * delta
			_sidestep = (_sidestep.move_toward(Vector2.ZERO, delta * .67) + steer * delta).limit_length(minf(1.6, left * 2.4))
			point += Vector3(_sidestep.x, _sidestep.y, 0)
		velocity = (point - global_position) / delta
		_turn(AsterArt.horizontal(velocity), delta)
		move_and_slide()
		if global_position.distance_squared_to(point) > .0001:
			# Interrupted routes hand control back to ordinary collision-aware AI.
			_formation_end = 0
			return true
	if _formation_step == until:
		if leg == 2:
			state = &"cruise"
		if leg == _formation_end:
			gate_reached = trial
			_formation_end = 0
		else:
			_formation_leg += 1
	return true

func setup(game: Node, enemy_kind: Kind, formation_offset: Vector2) -> void:
	super.setup(game, enemy_kind, formation_offset)
	max_hp = _balance.flyer_hp
	hp = max_hp
	_power = _balance.flyer_damage
	_speed = _balance.flyer_speed
	_fall_time = 1.65
	_orbit_angle = randf() * TAU
	_turn_side = -1.0 if get_instance_id() % 2 == 0 else 1.0
	motion_mode = MOTION_MODE_FLOATING
	collision_mask = COVER
	state = &"cruise"

func _build_hitbox() -> void:
	_build_flight_body(0.35, 1.45, -0.08)

func _build_flight_body(radius: float, height: float, depth: float) -> void:
	_body_hitbox = CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = radius
	capsule.height = height
	_body_hitbox.shape = capsule
	_body_hitbox.position = Vector3(0, 0.64, depth)
	_body_hitbox.rotation.x = PI * 0.5
	add_child(_body_hitbox)

func is_airborne() -> bool:
	return hp > 0.0

func _build_shell() -> void:
	_shell = _new_part(_look, &"Body", &"flyer")
	_build_jaws()
	_build_flight_legs()
	_tail.position = Vector3(0, 0.63, 0.52)
	_look.add_child(_tail)
	var abdomen := _new_part(_tail, &"Tail", &"flyer_tail", Vector3.ZERO, Vector3.ONE, false)
	_needle = _hinge(_tail, Vector3(0, -.985, .035))
	var stylet := _new_part(_needle, &"Needle", &"flight_needle", Vector3.ZERO, Vector3.ONE, false)
	for side: float in [-1.0, 1.0]:
		var wing := Node3D.new()
		wing.position = Vector3(side * 0.22, 0.80, -0.06)
		_look.add_child(wing)
		_wings.append(wing)
		var membrane := _new_part(wing, &"WingPrimary", &"flyer_wing", Vector3.ZERO,
			Vector3(side, 1.0, 1.0), false, &"flyer_wing")
		var hindwing := _new_part(wing, &"WingTrailing", &"hindwing", Vector3(0, -.065, .33),
			Vector3(side * .77, .86, .79), false, &"flyer_wing")
		hindwing.rotation.y = -side * .48
		_register_organ(Zone.WING, _balance.wing_hp, [membrane, hindwing])
	_register_organ(Zone.TAIL, _balance.tail_hp, [abdomen, stylet])

func _build_flight_legs() -> void:
	for side: float in [-1, 1]:
		var joint := Node3D.new()
		joint.position = Vector3(side * .164, .484, -.016)
		_look.add_child(joint)
		_flight_legs.append(joint)
		_new_part(joint, &"FlightLegs", &"flight_legs", Vector3.ZERO, Vector3(side, 1, 1), false)

func launch_from_nest(depth := 0.0) -> void:
	state = &"launch"
	_nest_top = global_position + Vector3.UP * (4.1 + depth) + Vector3.FORWARD * 2.45
	_launch_wait = randf_range(0.18, 0.52)

func _organ_hit(organ: Organ) -> void:
	if organ.zone != Zone.WING or organ.hp <= 0.0:
		return
	var integrity := 0.0
	for part in _organs:
		if part.zone == Zone.WING:
			integrity += part.hp / part.max_hp
	_wing_speed_factor = 1.0 - _balance.wing_speed_loss * (1.0 - integrity * 0.5)

func ground_in_storm() -> void:
	if hp <= 0.0:
		return
	awards_kill = false
	damage(hp, Vector3.INF, Vector3.UP, INF)

func _on_death() -> void:
	motion_mode = MOTION_MODE_GROUNDED
	velocity.y = minf(0.0, velocity.y)
	var capsule := _body_hitbox.shape as CapsuleShape3D
	capsule.radius = minf(capsule.radius, 0.48)
	capsule.height = 1.12
	_body_hitbox.rotation = Vector3.ZERO
	_body_hitbox.position = Vector3(0, 0.585, 0)

func _move(delta: float) -> void:
	if _formation(delta):
		return
	if state == &"launch":
		_launch(delta)
		return
	if not _player_visible and _player_search_left > 0.0:
		_victim = null
		state = &"cruise"
		_approach(_last_seen_player + Vector3.UP * FLIGHT_HEIGHT, delta)
		return
	_base_scan_left -= delta
	var victim: Node3D
	if _player_visible and _game.player.alive:
		victim = _game.player
	else:
		if _base_scan_left <= 0.0 or not is_instance_valid(_base_victim) or _base_victim.hp <= 0.0:
			_base_victim = _choose_victim()
			_base_scan_left = 0.41
		victim = _base_victim
	if not is_instance_valid(victim):
		if state == &"needle_aim":
			state = &"cruise"
		return
	if victim != _victim:
		_victim = victim
		state = &"cruise"
	_flight_left = maxf(0.0, _flight_left - delta)
	var point := _aim_position(victim)
	if kind == Kind.FLYER and _needle_attack(victim, point, delta):
		return
	match state:
		&"dive":
			_dive(victim, point, delta)
		&"recover":
			_cruise(_recovery_point, delta)
			if _flight_left <= 0.0:
				state = &"cruise"
		_:
			var offset := point - hit_point()
			if AsterArt.horizontal(offset).length_squared() <= DIVE_RANGE * DIVE_RANGE and absf(offset.y) < 7.0 and _clear_to(point, victim):
				if victim is AsterPlayer and not _game.assault.can_dive_at_player():
					_orbit_angle += delta * 0.76
					var orbit := Vector3(cos(_orbit_angle) * 5.4, FLIGHT_HEIGHT + 1.9, sin(_orbit_angle) * 5.4)
					_cruise(point + orbit, delta)
					return
				state = &"dive"
				_flight_left = DIVE_TIME
				_dive(victim, point, delta)
			else:
				_approach(point + Vector3.UP * FLIGHT_HEIGHT, delta)

func _needle_attack(victim: Node3D, point: Vector3, delta: float) -> bool:
	if _tail_disabled or _needle_spent:
		if state == &"needle_aim":
			state = &"cruise"
		return false
	var reach := minf(Roles.NEEDLE_RANGE, _balance.shooter_range)
	var offset := point - hit_point()
	if state == &"cruise" and offset.length_squared() <= reach * reach and AsterArt.horizontal(offset).length() > DIVE_RANGE and _clear_to(point, victim):
		state = &"needle_aim"
		_flight_left = Roles.NEEDLE_AIM
	if state != &"needle_aim":
		return false
	if offset.length_squared() > reach * reach or not _clear_to(point, victim):
		state = &"cruise"
		return false
	velocity = Vector3.ZERO
	_turn(AsterArt.horizontal(offset), delta)
	if _flight_left <= 0.:
		# Distal point of the animated stylet, in joint-local coordinates.
		var origin := _needle.to_global(Vector3(0, .038, -.889))
		var block := AsterArt.ray(get_world_3d(), origin, point, COVER)
		if block.is_empty() or AsterArt.hit_target(block.collider) == victim:
			_game.fire_quill(origin, point, self)
			_strike_left = STRIKE_TIME
		_needle_spent = true
		state = &"cruise"
	return true

func _launch(delta: float) -> void:
	_launch_wait -= delta
	if _launch_wait <= 0.0:
		_fly_toward(_nest_top, _speed * LAUNCH_SPEED_FACTOR, delta)
		if global_position.y > _nest_top.y - 0.32:
			state = &"cruise"

func _choose_victim() -> Node3D:
	if _player_visible and _game.player.alive:
		return _game.player
	var at := global_position
	var robot: Node3D = _game.closest_support(at, 5.0, at.z < AsterTerrain.FRONT_Z)
	if is_instance_valid(robot) and _clear_to(robot.attack_position(), robot):
		return robot
	var selected: Node3D
	var nearest := INF
	for group: Array in [_game.turrets, _game.active_sites]:
		for mount: Node3D in group:
			if mount.hp > 0.0 and not (mount is AsterTurret and mount.rebuilding):
				var distance := at.distance_squared_to(mount.global_position)
				if distance < nearest:
					selected = mount
					nearest = distance
	if selected != null:
		return selected
	var core: AsterStructure = _game.core
	if core.hp > 0.0:
		var distance := at.distance_squared_to(core.global_position)
		if distance < nearest:
			selected = core
			nearest = distance
	for structure: AsterStructure in _game.walls:
		if structure.hp > 0.0:
			var distance := at.distance_squared_to(structure.global_position)
			if distance < nearest:
				selected = structure
				nearest = distance
	return selected

func _aim_position(victim: Node3D) -> Vector3:
	if victim is AsterPlayer:
		return victim.global_position + Vector3.UP * 0.90
	if victim is AsterTurret or victim is AsterTurretSite or victim is AsterEngineer or victim is AsterAmmoDrone:
		return victim.attack_position()
	var structure := victim as AsterStructure
	var local := structure.to_local(global_position)
	if structure.is_core:
		return structure.to_global(Vector3(clampf(local.x, -1.85, 1.85), 1.7, AsterStructure.CORE_HALF.z + 0.12))
	var outside := local.z >= AsterStructure.WALL_CENTER
	var face := AsterStructure.OUTER_FACE if outside else AsterStructure.OUTER_FACE - AsterStructure.WALL_DEPTH
	if structure.is_gate:
		face = AsterStructure.GATE_PANEL_DEPTH * (0.5 if local.z >= 0.0 else -0.5)
	return structure.to_global(Vector3(clampf(local.x, -1.72, 1.72), 1.86, face + (0.22 if outside else -0.22)))

func _dive(victim: Node3D, point: Vector3, delta: float) -> void:
	if _flight_left <= 0.0 or not _clear_to(point, victim):
		_recover(point)
		return
	if hit_point().distance_squared_to(point) > DIVE_REACH * DIVE_REACH:
		_fly_toward(point - Vector3.UP * 0.23, _speed * 1.18, delta)
		return
	velocity = Vector3.ZERO
	_turn(AsterArt.horizontal(point - global_position), delta)
	_hit(victim)
	if _strike_left > 0.0:
		_recover(point)

func _recover(point: Vector3) -> void:
	_needle_spent = false
	var away := AsterArt.horizontal(global_position - point).normalized()
	if away.is_zero_approx():
		away = global_basis.z
	_recovery_point = global_position + away * 2.6 + away.cross(Vector3.UP) * (_turn_side * 2.1)
	_recovery_point.y = maxf(global_position.y + 1.8, point.y + FLIGHT_HEIGHT)
	_turn_side = -_turn_side
	_flight_left = RECOVERY_TIME
	state = &"recover"

func _cruise_y() -> float:
	return _balance.flyer_cruise_height - _body_hitbox.position.y

func _approach(point: Vector3, delta: float) -> void:
	# Keep the horde spread over the approaches even when only one nest
	# is hidden. Converge on the actual victim before the final dive.
	if horde_lane != 0.0:
		point.x += horde_lane * smoothstep(13.0, AsterAssault.MEETING_Z, global_position.z - point.z)
	# Return to the original attack or pickup height by the dive radius.
	# smoothstep's steepest slope is 1.5. Faster flyers need a longer descent.
	var level := _cruise_y()
	var lead := 1.5 * absf(level - point.y) * _speed / DESCENT_SPEED
	if lead > 0.001:
		var distance := AsterArt.horizontal(point - global_position).length()
		point.y = lerpf(point.y, level, smoothstep(DIVE_RANGE, DIVE_RANGE + lead, distance))
	_cruise(point, delta)

func _cruise(point: Vector3, delta: float) -> void:
	var forward := AsterArt.horizontal(point - global_position).limit_length(5.0)
	if not forward.is_zero_approx():
		var ahead := hit_point() + forward
		if not _clear_to(ahead):
			point = global_position + Vector3.UP * 2.8
		elif point.y < global_position.y:
			ahead.y = maxf(ahead.y - 2.2, point.y + 0.64)
			if not _clear_to(ahead):
				point.y = global_position.y
	_fly_toward(point, _speed, delta)

func _clear_to(point: Vector3, victim: Node3D = null) -> bool:
	var hit := AsterArt.ray(get_world_3d(), hit_point(), point, COVER)
	return hit.is_empty() or (victim != null and AsterArt.hit_target(hit.collider) == victim)

func _fly_toward(point: Vector3, speed: float, delta: float) -> void:
	var offset := point - global_position
	var desired := (AsterArt.horizontal(offset) * 3.2).limit_length(speed * _wing_speed_factor)
	desired.y = clampf(offset.y * 3.6, -DESCENT_SPEED, 7.0) * _wing_speed_factor
	if state != &"launch":
		desired += air_drift.limit_length(3.4) * (0.45 if state == &"dive" else 1.0)
	velocity = velocity.move_toward(desired, delta * 33.0)
	_turn(AsterArt.horizontal(velocity), delta)
	move_and_slide()

# Only the scheduled physics path may defer the mechanical hinges.
# Manual pose calls, including ones from a physics callback, stay eager.
func _physics_process(delta: float) -> void:
	_flight_tick = is_physics_processing() and Engine.is_in_physics_frame()
	super._physics_process(delta)
	_flight_tick = false

func _update_pose(delta: float) -> void:
	_phase += delta * 5.2
	var swing := sin(_phase * 7.5) * _wing_speed_factor
	if state == &"launch" and _launch_wait > 0.0:
		swing = -0.65
	var strike := smoothstep(0.0, 1.0, _strike_left / STRIKE_TIME)
	var phase_sine := sin(_phase)
	var body_position := _look.position
	body_position.y = phase_sine * 0.064
	var tilt := _look.rotation
	tilt.x = lerpf(tilt.x, clampf(velocity.y * 0.054, -0.35, 0.29) - strike * 0.16, minf(delta * 10.0, 1.0))
	var bank := clampf(global_basis.x.dot(velocity) * 0.042, -0.26, 0.26)
	var responsive := kind == Kind.FLYER
	if responsive:
		# Body lag intentionally uses the previous bank. Wings use the new one.
		bank += _wing_bank + _hit_recoil.x * (_flash / .16) * .14
	tilt.z = lerpf(tilt.z, bank, minf(delta * 8.0, 1.0))
	var tail := _tail.rotation
	tail.x = sin(_phase - 0.8) * 0.12 + strike * 0.48
	tail.y = sin(_phase * 0.68) * 0.08
	if responsive:
		var heading := rotation.y
		var turn := angle_difference(_wing_yaw, heading)
		_wing_yaw = heading
		_wing_bank = lerpf(_wing_bank, clampf(turn / delta * .095, -.35, .35), minf(1.0, delta * 6.0))
		_wing_tuck = move_toward(_wing_tuck, 1.0 if state == &"dive" else 0.0, delta * 5.0)
		body_position.x = _hit_recoil.x * (_flash / .16) * .065
		tail.y -= _wing_bank * .69
		tail.x += _wing_tuck * .39
		_needle.rotation = Vector3(.12 * sin(_phase - 1.04) + .21 * _wing_tuck, -.37 * _wing_bank, 0)
		if state == &"needle_aim":
			var aim := smoothstep(0., .72, 1. - _flight_left / Roles.NEEDLE_AIM)
			tail.x += .68 * aim
			tail.y *= 1. - aim
			_needle.rotation = _needle.rotation.lerp(Vector3(-.96, 0, 0), aim)
			tilt.x += .13 * aim
	_look.position = body_position
	_look.rotation = tilt
	_tail.rotation = tail
	# Keep the body, aim, needle socket and broad-phase proxy live. Only
	# the latest angles of the visible hinges are needed at the next read.
	_flight_swing = swing
	_flight_strike = strike
	_pending_flight = _flight_tick and hp > 0.
	if not _pending_flight:
		_write_flight_joints()

func sync_joints() -> void:
	super.sync_joints()
	if _pending_flight:
		_pending_flight = false
		_write_flight_joints()

func _write_flight_joints() -> void:
	var swing := _flight_swing
	_pose_jaws(.10 + .14 * swing, _flight_strike)
	if not _flight_legs.is_empty():
		var rest := .035 * swing
		_flight_legs[0].rotation = Vector3(sin(_phase) * .16 + rest, 0, 0)
		_flight_legs[1].rotation = Vector3(sin(_phase + PI) * .16 + rest, 0, 0)
	# All three flight rigs have two wing hinges. Preserve the initial
	# Vector3 rounding before applying the Flyer's asymmetric tuck and bank.
	var left := Vector3(0.055 * swing, -0.08 * swing, -(0.20 + swing * 0.58))
	var right := Vector3(left.x, -left.y, -left.z)
	if kind == Kind.FLYER:
		var flap := .20 + swing * lerpf(.56, .31, _wing_tuck)
		var lean := _wing_bank * .30
		left.y += _wing_tuck * .24
		right.y -= _wing_tuck * .24
		left.z = -flap - lean
		right.z = flap - lean
		left.x += .11 * _wing_tuck + .035 * sin(_phase * 15.0 + .7)
		right.x += .11 * _wing_tuck + .035 * sin(_phase * 15.0 - .7)
	elif kind == Kind.KAMIKAZE:
		left.y += _wing_tuck * .84
		right.y -= _wing_tuck * .84
		left.z *= 1.0 - .78 * _wing_tuck
		right.z *= 1.0 - .78 * _wing_tuck
	_wings[0].rotation = left
	_wings[1].rotation = right

func _update_fall(delta: float) -> void:
	# Damp horizontal drift only so the body reaches the sand from cruise height.
	if not is_on_floor():
		var drag := maxf(0.0, 1.0 - delta * 1.5)
		velocity.x *= drag
		velocity.z *= drag
		velocity.y -= 23.0 * delta
		move_and_slide()
		if is_on_floor():
			velocity = Vector3.ZERO
	var side := 1.0 if _wings[1].get_child(0).visible else -1.0
	_look.rotation.z = move_toward(_look.rotation.z, side * 1.4, delta * 2.8)
	_look.rotation.x = move_toward(_look.rotation.x, 0.0 if is_on_floor() else -0.66, delta * 4.8)
	# Roll about the shell, not the root at ground level. Offsets measured
	# from the two rigs at rest and nose down.
	var support := Vector2(.53, .86) if kind == Kind.TRANSPORTER else Vector2(.245, .54)
	var height := lerpf(support.x, support.y, absf(_look.rotation.x) / .66)
	_look.position = Vector3(.8 * side, height, 0) * (absf(_look.rotation.z) / 1.4)
	_tail.rotation.x = move_toward(_tail.rotation.x, 0.48, delta * 2.8)
	_wings[0].rotation.z = move_toward(_wings[0].rotation.z, 1.9 if side > 0 else 1.0, delta * 4.2)
	_wings[1].rotation.z = move_toward(_wings[1].rotation.z, -1.9 if side < 0 else -1.0, delta * 4.2)
