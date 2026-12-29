class_name AsterSpecialFlyer
extends AsterFlyingBug

# Open landing points on the elevated central court, in map source units.
const LANDING_SITES := [
	Vector3(-15.7, 13.50, -9.8), Vector3(-12.2, 13.50, -10.0),
	Vector3(-14.6, 13.50, -14.6), Vector3(-11.4, 13.50, -17.3),
]
const DELIVERY_PASSAGE := Vector3(-11.2, 30.0, -2.0)
const DELIVERY_CLEAR_HEIGHT := 5.6

var _passenger: AsterBug
var _drop_site := Vector3.ZERO
var _delivery_route := PackedVector3Array()
var _delivery_step := 0
var _scan_left := 0.0
var _grips: Array[Node3D] = []
var _talons: Array[Node3D] = []
var _grips_disabled := false

func setup(game: Node, enemy_kind: Kind, formation_offset: Vector2) -> void:
	super.setup(game, enemy_kind, formation_offset)
	if kind == Kind.KAMIKAZE:
		max_hp = _balance.kamikaze_hp
		_speed = _balance.kamikaze_speed
		_fall_time = 0.12
	else:
		max_hp = _balance.transporter_hp
		_speed = _balance.transporter_speed
	hp = max_hp

func _build_hitbox() -> void:
	if kind == Kind.KAMIKAZE:
		_build_flight_body(0.29, 1.66, 0.26)
	else:
		_build_flight_body(0.64, 2.58, -0.05)

func _build_shell() -> void:
	var small := kind == Kind.KAMIKAZE
	_shell = _new_part(_look, &"Body", &"kamikaze_shell" if small else &"transporter_shell")
	_build_jaws()
	if small:
		_build_flight_legs()
	_tail.position = Vector3(0, 0.60, 0.36) if small else Vector3(0, 0.64, 0.91)
	_look.add_child(_tail)
	var abdomen := _new_part(_tail, &"Tail", &"kamikaze_sac" if small else &"transporter_tail",
		Vector3.ZERO, Vector3.ONE, true, &"kamikaze_sac" if small else &"")
	if small:
		_register_organ(Zone.SAC, _balance.sac_hp, [abdomen])
	for side: float in [-1.0, 1.0]:
		var wing := Node3D.new()
		wing.position = Vector3(side * (0.20 if small else 0.39), 0.76 if small else 0.95, -0.14)
		_look.add_child(wing)
		_wings.append(wing)
		var size := 0.76 if small else 1.64
		var forewing := _new_part(wing, &"WingPrimary", &"flyer_wing", Vector3.ZERO, Vector3(side * size, size, size),
			false, &"flyer_wing")
		var hindwing := _new_part(wing, &"WingTrailing", &"hindwing", Vector3(0.0, -0.065, 0.33),
			Vector3(side * size * 0.77, size * 0.86, size * 0.79), false, &"flyer_wing")
		hindwing.rotation.y = -side * 0.48
		var strength := _balance.kamikaze_wing_hp if small else _balance.transporter_wing_hp
		_register_organ(Zone.WING, strength, [forewing, hindwing])
		if not small:
			for depth: float in [-0.56, 0.34]:
				var grip := Node3D.new()
				grip.position = Vector3(side * 0.43, 0.51, depth)
				_look.add_child(grip)
				_grips.append(grip)
				var module := &"GripFore" if depth < 0 else &"GripRear"
				var claw := _new_part(grip, module, &"transporter_grip", Vector3.ZERO, Vector3(side, 1, 1),
					true, &"transporter_grip")
				var palm := Vector3(.088 * side, -.563, -.071 if depth < 0 else -.277)
				var wrist := _hinge(grip, palm)
				var talon := _new_part(wrist, &"Talon", &"grip_fingers", Vector3.ZERO,
					Vector3(side, 1, 1), true, &"transporter_grip")
				_talons.append(wrist)
				_register_organ(Zone.GRIP, _balance.grip_hp, [claw, talon])

func _organ_hit(organ: Organ) -> void:
	super._organ_hit(organ)
	if organ.zone == Zone.GRIP and organ.hp <= 0.0:
		_grips_disabled = true
		_release(1.2)

func carry_from_nest(bug: AsterBug) -> void:
	_passenger = bug
	bug.transport = self
	bug.begin_carry()
	_hold_passenger()
	_delivery_route.clear()
	_delivery_step = 0

func _move(delta: float) -> void:
	if _formation(delta):
		_hold_passenger()
		return
	if kind == Kind.KAMIKAZE or state == &"launch":
		super._move(delta)
		return
	if is_instance_valid(_passenger):
		if _passenger.hp <= 0.0 or (_passenger.state != &"carried" and not _eligible_passenger(_passenger)):
			_passenger.transport = null
			_passenger = null
		elif _passenger.state == &"carried":
			if _delivery_route.is_empty():
				_drop_site = _choose_drop_site()
				if not _drop_site.is_finite():
					_release(1.2)
					return
				var passage := AsterRedCanyon.authored(DELIVERY_PASSAGE)
				_delivery_route = PackedVector3Array([Vector3(passage.x, maxf(_cruise_y(), passage.y), 20.6),
					passage, _drop_site + Vector3.UP * DELIVERY_CLEAR_HEIGHT])
			_deliver(delta)
			return
	if _grips_disabled:
		super._move(delta)
		return
	if not is_instance_valid(_passenger):
		_scan_left -= delta
		if _scan_left <= 0.0:
			_scan_left = 0.55
			_select_passenger()
	if is_instance_valid(_passenger):
		_pick_up(delta)
	else:
		super._move(delta)

func _cruise_y() -> float:
	if kind == Kind.KAMIKAZE:
		return minf(super._cruise_y(), Roles.LOW_FLIGHT - _body_hitbox.position.y)
	return super._cruise_y()

func _choose_victim() -> Node3D:
	if kind != Kind.KAMIKAZE or _player_visible or global_position.z < AsterTerrain.FRONT_Z:
		return super._choose_victim()
	var nearest := INF
	var selected: AsterStructure
	for wall: AsterStructure in _game.walls:
		if wall.hp <= 0.0 or not wall.blocking:
			continue
		var distance := global_position.distance_squared_to(wall.global_position)
		if distance < nearest:
			nearest = distance
			selected = wall
	return selected if selected != null else super._choose_victim()

func _dive(victim: Node3D, point: Vector3, delta: float) -> void:
	if kind != Kind.KAMIKAZE:
		super._dive(victim, point, delta)
		return
	var offset := point - hit_point()
	var contact := offset.length_squared() < (0.67 if victim is AsterPlayer else 0.78) ** 2
	if not contact:
		if _flight_left <= 0.0 or not _clear_to(point, victim):
			_recover(point)
			return
		_fly_toward(point - Vector3.UP * 0.64, _speed * 1.25, delta)
		for index in range(get_slide_collision_count()):
			var collider := get_slide_collision(index).get_collider() as CollisionObject3D
			if collider != null and AsterArt.hit_target(collider) == victim:
				contact = true
				break
	if contact:
		_detonate_on_contact()

func _detonate_on_contact() -> void:
	awards_kill = false
	hp = 0.0
	_finish_death()

func has_passenger() -> bool:
	return is_instance_valid(_passenger) and _passenger.hp > 0.0 and _passenger.state == &"carried"

func _eligible_passenger(bug: AsterBug) -> bool:
	return bug.kind == Kind.GROUND and bug.hp > 0.0 and bug.state in [&"incoming", &"front", &"approach"] \
		and bug.global_position.z > AsterTerrain.FRONT_Z + 1.3 and bug.global_position.z < 119.0

func _select_passenger() -> void:
	var nearest := _balance.transporter_pickup_range ** 2
	for bug: AsterBug in _game.assault.enemies:
		if not _eligible_passenger(bug) or is_instance_valid(bug.transport):
			continue
		var distance := AsterArt.horizontal(global_position - bug.global_position).length_squared()
		if distance < nearest:
			nearest = distance
			_passenger = bug
	if is_instance_valid(_passenger):
		_passenger.transport = self

func _pick_up(delta: float) -> void:
	state = &"transport_pickup"
	var passenger_point := _passenger.global_position + Vector3.UP * 1.40
	var offset := passenger_point - global_position
	var clear := _clear_to(passenger_point)
	if offset.length_squared() < 0.90 and clear:
		_drop_site = _choose_drop_site()
		if not _drop_site.is_finite():
			_release(0.0)
			_scan_left = 1.0
			return
		_passenger.begin_carry()
		var passage := AsterRedCanyon.authored(DELIVERY_PASSAGE)
		var approach := Vector3(passage.x, maxf(_cruise_y(), passage.y), maxf(global_position.z, 20.6))
		_delivery_route = PackedVector3Array([approach, passage, _drop_site + Vector3.UP * DELIVERY_CLEAR_HEIGHT])
		_delivery_step = 0
		return
	if AsterArt.horizontal(offset).length_squared() > 13.0 or not clear:
		_approach(passenger_point + Vector3.UP * 2.2, delta)
	else:
		_fly_toward(passenger_point + _passenger.velocity * 0.15, _speed * 0.88, delta)

func _choose_drop_site() -> Vector3:
	var first := randi_range(0, LANDING_SITES.size() - 1)
	for attempt in range(LANDING_SITES.size()):
		var site: Vector3 = LANDING_SITES[(first + attempt) % LANDING_SITES.size()]
		var point := AsterRedCanyon.authored(site)
		var clear_column := true
		for offset: Vector3 in [Vector3.ZERO, Vector3.LEFT * .72, Vector3.RIGHT * .72,
				Vector3.FORWARD * .72, Vector3.BACK * .72]:
			var at := point + offset
			var floor_hit := AsterArt.ray(get_world_3d(), at + Vector3.UP * (DELIVERY_CLEAR_HEIGHT + 1.9),
				at - Vector3.UP * .20, COVER)
			if floor_hit.is_empty() or absf(floor_hit.position.y - point.y) > .16 or floor_hit.normal.y < .86:
				clear_column = false
				break
		if clear_column:
			return point
	return Vector3.INF

func _deliver(delta: float) -> void:
	state = &"transport_delivery"
	var goal := _delivery_route[_delivery_step]
	# Descend to the authored passage before the final leg into the courtyard.
	if _delivery_step == 1:
		_approach(goal, delta)
	else:
		_cruise(goal, delta)
	_hold_passenger()
	if AsterArt.horizontal(goal - global_position).length_squared() < 0.44 and absf(goal.y - global_position.y) < 0.72:
		_delivery_step += 1
		if _delivery_step == _delivery_route.size():
			_release(0.10)

func _hold_passenger() -> void:
	if is_instance_valid(_passenger) and _passenger.state == &"carried":
		_passenger.global_position = global_position + Vector3.DOWN * 1.43 + global_basis.z * 0.05
		_passenger.rotation.y = rotation.y

func _release(stun: float) -> void:
	if not is_instance_valid(_passenger):
		return
	if _passenger.hp > 0.0 and _passenger.state == &"carried":
		var momentum := AsterArt.horizontal(velocity).limit_length(3.1) if stun > 1.0 else Vector3.ZERO
		_passenger.release_from_transport(momentum, stun)
	else:
		_passenger.transport = null
	_passenger = null

func _on_death() -> void:
	if kind == Kind.KAMIKAZE:
		var point := hit_point()
		_game.effects.kamikaze_impact(point, _balance.kamikaze_radius)
		_game.bug_blast(point, _balance.kamikaze_damage, _balance.kamikaze_radius, false, _balance.kamikaze_penetration)
		_look.hide()
	else:
		_release(randf_range(1.0, 2.0))
		super._on_death()

func _update_pose(delta: float) -> void:
	super._update_pose(delta)
	if kind == Kind.KAMIKAZE:
		var pulse := 1.0 + sin(_phase * 2.8) * 0.055 + (0.07 if state == &"dive" else 0.0)
		_tail.scale = Vector3.ONE * pulse
		_wing_tuck = move_toward(_wing_tuck, 1.0 if state == &"dive" else 0.0, 4.7 * delta)
		for index in _wings.size():
			var side := -1.0 if index == 0 else 1.0
			_wings[index].rotation.y -= side * _wing_tuck * .84
			_wings[index].rotation.z *= 1.0 - .78 * _wing_tuck
	else:
		var holding := has_passenger()
		if holding:
			_passenger._seat_passenger()
		for index in range(_grips.size()):
			var side := -1.0 if index < 2 else 1.0
			var open := -0.12 if holding else 0.28
			_grips[index].rotation.z = lerpf(_grips[index].rotation.z, side * open, minf(delta * 8.0, 1.0))
			var curl := -.36 if holding else (.25 if state == &"transport_pickup" else .08)
			_talons[index].rotation.z = move_toward(_talons[index].rotation.z, side * curl, delta * 3.4)
