class_name AsterBug
extends CharacterBody3D

signal died(bug: AsterBug)

enum Kind { GROUND, CLIMBER, FLYER, TANK, CATAPULT, KAMIKAZE, TRANSPORTER, RAM, SHOOTER, SUPER_TANK }

const Zone = AsterDamage.Zone

class Organ:
	var zone: int
	var hp: float
	var max_hp: float
	var visuals: Array[MeshInstance3D]
	var hitboxes: Array[Area3D] = []

static var _organ_shapes: Dictionary[Vector3, BoxShape3D] = {}

const ATTACK_REACH := 1.25
const ENGINEER_NOTICE_RANGE := 4.2
const WINDUP_TIME := 0.21
const STRIKE_TIME := 0.25
const FALL_TIME := 0.42

var hp: float
var max_hp: float
var kind: Kind
var transport: AsterFlyingBug
var awards_kill := true
var killed_by: Node3D
var _burn_source: Node3D
var _burn_left := 0.0
var _burn_tick_left := 0.0
var climber: bool
var state: StringName = &"front"
var wall: AsterStructure
var _power: float
var _zone_armor: PackedFloat32Array
var _organs: Array[Organ] = []
var _leg_damage := 0.0
var _tail_disabled := false
var _speed: float
var _formation_offset := Vector2.ZERO
var _entry := PackedVector3Array()
var _entry_index := 0
var _confined_entry_points := 0
var _rock_block_time := 0.0
var _detour := PackedVector3Array()
var _detour_index := 0
var _detour_goal := Vector3.INF
var _game: Node
var _balance: AsterBalance
var _look := Node3D.new()
var _legs: Array[Node3D] = []
var _jaws: Array[Node3D] = []
var _shell: MeshInstance3D
var _tail := Node3D.new()
var _sting: Node3D
var _phase := 0.0
var _step_travel := 0.0
var _step_side := 1.0
var _flash := 0.0
var _hit_recoil := Vector3.ZERO
var _stride_phase := 0.0
var _stride_weight := 0.0
var _wing_sounding := false
var _body_contact := false
var _hurt_audio_left := 0.0
var _voice_left := 0.0
var _death_left := 0.0
var _fall_time := FALL_TIME
var _wounds: Array[MeshInstance3D] = []
var _next_wound := 0
var _bleed_time := 0.0
var _drip_timer := 0.0
var _climb_pitch := 0.0
var _ground_tilt := Vector2.ZERO
var _windup_left := 0.0
var _strike_left := 0.0
var _attack_target: Node
var _attack_contact := false
var _chassis_lift := 0.0
var _attack := 0.25
var _updated := 0.0
var _ramp_turret: AsterTurret
var _past_outwork := false
var _landing_stun := 0.0
var _airborne_corpse := false
var _sight_left := 0.0
var _player_visible := false
var _last_seen_player := Vector3.INF
var _player_search_left := 0.0

func setup(game: Node, enemy_kind: Kind, formation_offset: Vector2) -> void:
	_game = game
	_balance = game.balance
	kind = enemy_kind
	climber = kind == Kind.CLIMBER
	_zone_armor = _balance.bug_armor(kind)
	_formation_offset = formation_offset
	max_hp = _balance.climber_hp if climber else _balance.ground_hp
	hp = max_hp
	_power = _balance.climber_damage if climber else _balance.ground_damage
	_speed = _balance.climber_speed if climber else _balance.ground_speed
	collision_layer = AsterArt.ENEMY
	collision_mask = AsterArt.SOLID | AsterArt.TANK
	floor_snap_length = 0.20
	_build_hitbox()
	add_child(_look)
	add_to_group(&"wall_occupants")
	_build_shell()
	_phase = float(get_instance_id() % 37)
	_stride_phase = fmod(_phase * 0.27, 1.0)
	_step_travel = randf_range(0.0, 0.58)
	_voice_left = randf_range(1.9, 12.8)
	_sight_left = fmod(_phase, 7.0) * 0.018

func _build_hitbox() -> void:
	var hitbox := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.52
	capsule.height = 1.13
	hitbox.shape = capsule
	hitbox.position.y = 0.58
	add_child(hitbox)

func _build_shell() -> void:
	_shell = AsterModels.attach(_look, &"bug") if climber else _new_part(_look, &"Body", &"bug")
	if not climber:
		_build_jaws()
	_shell.lod_bias = 0.76
	_tail.position = Vector3(0.0, 0.67, 0.57)
	_look.add_child(_tail)
	var tail_model := AsterModels.attach(_tail, &"bug_tail", Vector3.ZERO, Vector3.ONE, false) if climber \
		else _new_part(_tail, &"Tail", &"bug_tail", Vector3.ZERO, Vector3.ONE, false, &"bug_tail")
	tail_model.lod_bias = 0.78
	_sting = Node3D.new()
	_sting.position = Vector3(0.0, 0.48, 0.51)
	_tail.add_child(_sting)
	var sting_model := AsterModels.attach(_sting, &"bug_sting", Vector3.ZERO, Vector3.ONE, false) if climber \
		else _new_part(_sting, &"Sting", &"bug_sting", Vector3.ZERO, Vector3.ONE, false, &"bug_sting")
	sting_model.lod_bias = 0.78
	_register_organ(Zone.TAIL, _balance.tail_hp, [tail_model, sting_model])
	for side: float in [-1.0, 1.0]:
		var foot_mesh: StringName = &"leg_left" if side < 0.0 else &"leg_right"
		var claw_mesh: StringName = &"claw_left" if side < 0.0 else &"claw_right"
		var sockets: Array[Vector3] = [
			Vector3(side * 0.260, 0.538, -0.535),
			Vector3(side * 0.315, 0.579, -0.155),
			Vector3(side * 0.295, 0.573, 0.403),
		]
		for index in range(sockets.size()):
			var joint := Node3D.new()
			joint.position = sockets[index]
			_look.add_child(joint)
			_legs.append(joint)
			var part := claw_mesh if index == 0 else foot_mesh
			var module: StringName = [&"Fore", &"Mid", &"Hind"][index]
			var limb := AsterModels.attach(joint, part, Vector3.ZERO, Vector3.ONE, false) if climber \
				else _new_part(joint, module, part, Vector3.ZERO, Vector3(side, 1, 1), false, part)
			limb.lod_bias = 0.72
			_register_organ(Zone.LEG, _balance.leg_hp, [limb])

func _new_part(parent: Node3D, module: StringName, node_name: StringName,
		at := Vector3.ZERO, size := Vector3.ONE, shadows := true, legacy := &"") -> MeshInstance3D:
	return AsterFaunaModels.attach(kind, parent, module, node_name, at, size, shadows, legacy)

func _build_jaws() -> void:
	var socket: Vector3 = AsterFaunaModels.JAWS[kind]
	for side: float in [-1, 1]:
		var joint := Node3D.new()
		joint.position = socket * Vector3(side, 1, 1)
		_look.add_child(joint)
		_jaws.append(joint)
		_new_part(joint, &"Jaw", &"mandible", Vector3.ZERO, Vector3(side, 1, 1), false)

func _pose_jaws(openness: float, impact: float) -> void:
	for index in range(_jaws.size()):
		var side := -1.0 if index == 0 else 1.0
		_jaws[index].rotation.y = side * (-.10 - openness * .26 + impact * .20)
		_jaws[index].rotation.x = .035 * sin(_phase * 1.23) + openness * .087


func set_entry_path(points: PackedVector3Array, confined_points := 0) -> void:
	if not points.is_empty():
		_entry = points
		_entry_index = 0
		_confined_entry_points = confined_points
		state = &"incoming"

func hit_point() -> Vector3:
	return global_position + Vector3.UP * 0.64

func _register_organ(zone: int, strength: float, visuals: Array[MeshInstance3D]) -> void:
	var organ := Organ.new()
	organ.zone = zone
	organ.hp = strength
	organ.max_hp = strength
	organ.visuals = visuals
	for visual in visuals:
		var legacy: StringName = visual.get_meta(AsterFaunaModels.ORGAN_SOURCE, &"")
		var bounds := AsterModels.bounds(legacy) if legacy != &"" else visual.get_aabb()
		var extents := (bounds.size * visual.scale.abs() * Vector3(0.86, 0.86, 0.86)).max(Vector3.ONE * 0.10)
		if not _organ_shapes.has(extents):
			var box := BoxShape3D.new()
			box.size = extents
			_organ_shapes[extents] = box
		var area := Area3D.new()
		area.collision_layer = AsterArt.BUG_ORGAN
		area.collision_mask = 0
		area.monitoring = false
		area.monitorable = false
		var bounds_center := bounds.get_center()
		if legacy in [&"claw_left", &"leg_left"]:
			bounds_center.x = -bounds_center.x
		area.position = visual.transform * bounds_center
		area.rotation = visual.rotation
		area.set_meta(&"target", self)
		area.set_meta(&"organ", _organs.size())
		var shape := CollisionShape3D.new()
		shape.shape = _organ_shapes[extents]
		area.add_child(shape)
		visual.get_parent().add_child(area)
		organ.hitboxes.append(area)
	_organs.append(organ)

func is_tank() -> bool:
	return kind == Kind.TANK or kind == Kind.SUPER_TANK

func hit_zone(hit: Vector3, normal: Vector3) -> int:
	var local := _look.to_local(hit)
	var facing := (_look.global_basis.inverse() * normal).normalized()
	if facing.y < -0.45:
		return Zone.BELLY
	if facing.y > 0.50:
		return Zone.BACK
	var head_line := -0.62 if is_tank() else -0.32
	if local.z < head_line and facing.z < -0.36:
		return Zone.HEAD
	if absf(facing.x) > 0.46 and local.y < (0.53 if is_tank() else 0.37):
		return Zone.JOINT
	return Zone.SIDE

func damage(amount: float, hit := Vector3.INF, normal := Vector3.UP, penetration := 0.0, organ_index := -1, area_damage := false, source: Node3D = null) -> bool:
	if hp <= 0.0 or amount <= 0.0:
		return false
	var organ: Organ = _organs[organ_index] if organ_index >= 0 and organ_index < _organs.size() else null
	var zone := Zone.BODY
	if organ != null:
		zone = organ.zone
	elif hit.is_finite() and not area_damage:
		zone = hit_zone(hit, normal)
	var dealt := AsterDamage.after_armor(amount, _zone_armor[zone], penetration)
	var glanced := hit.is_finite() and not area_damage and dealt <= amount * AsterDamage.MIN_FRACTION
	hp = maxf(0.0, hp - dealt)
	if hit.is_finite():
		if glanced:
			var contact := _shell_contact(hit, normal) if organ == null else hit
			_game.effects.ricochet(contact, normal)
			_game.sound.bug_cue(AsterSound.BugCue.ARMOR_HIT, contact, kind, self)
		else:
			_flash = 0.16
			_hit_recoil = -(global_basis.transposed() * normal)
			if organ == null:
				_add_wound(hit, normal)
			if not area_damage:
				_game.sound.emit_event(&"bug_flesh", hit + normal * 0.06, 1.0, 1.0, Vector3.ZERO, self)
			_game.bug_fx.spray(hit + normal * 0.036, normal, hp == 0.0)
	if hp > 0.0 and organ != null and organ.hp > 0.0:
		_damage_organ(organ, dealt)
	if hp > 0.0:
		if not glanced and _hurt_audio_left <= 0.0:
			_hurt_audio_left = 0.62
			_game.sound.bug_cue(AsterSound.BugCue.HURT, hit_point(), kind, self)
	else:
		killed_by = source
		_finish_death()
	return glanced

func _shell_contact(hit: Vector3, normal: Vector3) -> Vector3:
	# Movement capsules can sit underneath the visible carapace.
	var bounds := _shell.get_aabb()
	var radii := (bounds.size * 0.5).max(Vector3.ONE * 0.001)
	var center := bounds.get_center()
	var offset := (_shell.to_local(hit) - center) / radii
	if offset.length_squared() >= 1.0:
		return hit
	var local_normal := _shell.global_basis.inverse() * normal
	var axis := local_normal.abs().max_axis_index()
	offset[axis] = 0.0
	offset[axis] = signf(local_normal[axis]) * sqrt(maxf(0.0, 1.0 - offset.length_squared()))
	var surface := _shell.to_global(center + offset * radii)
	return hit + (surface - hit).limit_length(0.70) if (surface - hit).dot(normal) > 0.0 else hit

func _damage_organ(organ: Organ, amount: float) -> void:
	var previous := organ.hp
	organ.hp = maxf(0.0, previous - amount)
	if organ.zone == Zone.LEG:
		_leg_damage += (previous - organ.hp) / organ.max_hp / _legs.size()
	_organ_hit(organ)
	if organ.hp > 0.0:
		return
	_game.sound.emit_event(&"bug_organ", hit_point(), 1.0, 1.0, Vector3.ZERO, self)
	for visual in organ.visuals:
		visual.hide()
	for hitbox in organ.hitboxes:
		hitbox.set_deferred(&"collision_layer", 0)
	if organ.zone == Zone.TAIL:
		_tail_disabled = true
	elif organ.zone == Zone.SAC:
		hp = 0.0

func _organ_hit(_organ: Organ) -> void:
	pass

func _finish_death() -> void:
	for organ in _organs:
		for hitbox in organ.hitboxes:
			hitbox.set_deferred(&"collision_layer", 0)
	remove_from_group(&"wall_occupants")
	set_deferred(&"collision_layer", 0)
	_airborne_corpse = state == &"carried" or state == &"transport_fall"
	if _airborne_corpse:
		_fall_time = 1.2
	_death_left = _fall_time
	set_physics_process(true)
	_game.sound.end_motion(AsterSound.emitter_key(self))
	if kind != Kind.KAMIKAZE:
		_game.sound.bug_cue(AsterSound.BugCue.DEATH, hit_point(), kind, self)
	_on_death()
	died.emit(self)

func _on_death() -> void:
	pass

func begin_carry() -> void:
	state = &"carried"
	velocity = Vector3.ZERO
	wall = null
	_climb_pitch = 0.0

func release_from_transport(carry_velocity: Vector3, stun: float) -> void:
	transport = null
	state = &"transport_fall"
	velocity = carry_velocity
	_landing_stun = stun

func _add_wound(hit: Vector3, normal: Vector3) -> void:
	var patch: MeshInstance3D
	if _wounds.size() < 2:
		patch = AsterBugFX.wound(_look)
		_wounds.append(patch)
	var slot := _next_wound % _wounds.size()
	patch = _wounds[slot]
	_next_wound = slot + 1
	# Keep the decal on the visible body in local space as the actor flinches.
	var contact := _look.to_local(_shell_contact(hit, normal))
	var outward := (_look.global_basis.inverse() * normal).normalized()
	var lift := .017
	if climber:
		var local := _look.to_local(hit)
		var center := Vector3(0, .591, -.64) if local.z < -.40 else Vector3(0, .700, .10)
		var span := Vector3(.307, .147, .40) if local.z < -.40 else Vector3(.481, .267, .66)
		var radial := ((local - center) / span).normalized()
		if radial.is_zero_approx():
			radial = Vector3.UP
		contact = center + radial * span
		outward = (radial / span).normalized()
		lift = .021
	if outward.is_zero_approx():
		outward = Vector3.UP
	var up := Vector3.RIGHT if absf(outward.y) > 0.92 else Vector3.UP
	var size := randf_range(0.24, 0.38)
	patch.transform = Transform3D(
		Basis.looking_at(-outward, up).rotated(outward, randf_range(-PI, PI)).scaled_local(Vector3.ONE * size),
		contact + outward * lift)
	_bleed_time = 1.30
	_drip_timer = 0.065

func _bleed(delta: float) -> void:
	if _bleed_time <= 0.0:
		return
	_bleed_time -= delta
	_drip_timer -= delta
	if _drip_timer <= 0.0:
		_drip_timer = 0.14
		_game.bug_fx.drip(_wounds[_next_wound - 1].global_position, velocity)

func ignite(source: Node3D = null) -> void:
	if hp <= 0.0:
		return
	if _burn_left <= 0.0:
		_burn_tick_left = maxf(0.01, _balance.incendiary_tick_period)
	_burn_source = source
	_burn_left = _balance.incendiary_duration

func _tick_burn(delta: float) -> void:
	if _burn_left <= 0.0:
		return
	_burn_tick_left -= minf(delta, _burn_left)
	_burn_left = maxf(0.0, _burn_left - delta)
	if _burn_tick_left > 0.00001:
		return
	var period := maxf(0.01, _balance.incendiary_tick_period)
	var ticks := 1 + floori(maxf(0.0, -_burn_tick_left) / period)
	_burn_tick_left += period * ticks
	_game.effects.burning_chitin(hit_point(), velocity)
	damage(_balance.incendiary_tick_damage * ticks, Vector3.INF, Vector3.UP, INF, -1, false, _burn_source)

func _physics_process(delta: float) -> void:
	if hp <= 0.0:
		_death_left -= delta
		if _death_left <= 0.0:
			queue_free()
		else:
			_update_fall(delta)
			_bleed(delta)
		return
	if _game.lost:
		return
	_hurt_audio_left = maxf(0.0, _hurt_audio_left - delta)
	_tick_burn(delta)
	if hp <= 0.0:
		return
	_attack = maxf(0.0, _attack - delta)
	_windup_left = maxf(0.0, _windup_left - delta)
	_strike_left = maxf(0.0, _strike_left - delta)
	_attack_contact = false
	_flash = maxf(0.0, _flash - delta)
	_voice_left -= delta
	if _voice_left <= 0.0:
		_voice_left = randf_range(6.3, 15.6)
		_game.sound.bug_cue(AsterSound.BugCue.CALL, hit_point(), kind, self)
	_bleed(delta)
	_update_player_sight(delta)
	_move(delta)
	if AsterAudioCatalog.WINGS.has(kind):
		var flying := is_airborne() and state != &"falling" and (state != &"launch" or velocity.length_squared() > 0.25)
		if flying != _wing_sounding:
			_wing_sounding = flying
			if flying:
				_game.sound.emit_event(&"wing_lift", hit_point(), 0.75, 1.0, Vector3.ZERO, self)
			else:
				_game.sound.end_motion(AsterSound.emitter_key(self))
		if flying:
			var rate := clampf(velocity.length() / 20.0, 0.0, 1.0)
			var approach := 1.22 if state == &"dive" else 1.0
			_game.sound.motion(AsterAudioCatalog.WINGS[kind], AsterSound.emitter_key(self), hit_point(), (0.50 + rate * 0.60) * approach, (0.88 + rate * 0.23) * approach, velocity)
	if not _attack_contact:
		_attack_target = null
		_windup_left = 0.0
	_update_pose(delta)

func is_airborne() -> bool:
	return false

func player_sight_range() -> float:
	return _balance.air_sight_range if is_airborne() else _balance.ground_sight_range

func _update_player_sight(delta: float) -> void:
	var player: AsterPlayer = _game.player
	if not player.alive or state in [&"carried", &"launch", &"falling"]:
		_player_visible = false
		_player_search_left = 0.0
		return
	_player_search_left = maxf(0.0, _player_search_left - delta)
	_sight_left -= delta
	if _sight_left > 0.0:
		return
	_sight_left = 0.13
	var range_limit := player_sight_range()
	if _player_visible:
		range_limit *= _balance.sight_tracking_multiplier
	_player_visible = _can_see_player(range_limit)
	if _player_visible:
		_last_seen_player = player.global_position
		_player_search_left = _balance.player_search_time

func _can_see_player(reach: float) -> bool:
	var player: AsterPlayer = _game.player
	var from := hit_point()
	var point := player.global_position + Vector3.UP * (0.56 if player.crouching else 0.92)
	if not player.alive or from.distance_squared_to(point) > reach * reach:
		return false
	return AsterArt.ray(get_world_3d(), from, point, AsterArt.SOLID | AsterArt.ACCESS).is_empty()

func _update_fall(delta: float) -> void:
	if _airborne_corpse:
		velocity.y -= 18.0 * delta
		move_and_slide()
	var fall := 1.0 - _death_left / _fall_time
	if fall > 0.62 and not _body_contact and kind != Kind.KAMIKAZE:
		_body_contact = true
		_game.sound.emit_event(&"bug_body", global_position + Vector3.UP * 0.2, 1.35 if is_tank() else 0.72, 1.0, Vector3.ZERO, self)
	_look.rotation.z = fall * fall * 1.39
	_look.position.y = -fall * 0.36
	_tail.rotation.x = move_toward(_tail.rotation.x, 0.48, delta * 2.8)
	_sting.rotation.x = move_toward(_sting.rotation.x, -0.47, delta * 3.0)

func _move(delta: float) -> void:
	if state == &"carried":
		return
	if state == &"transport_fall" or state == &"transport_stun":
		_land_from_transport(delta)
		return
	var step_origin := global_position
	if state == &"ledge":
		_climb_pitch = move_toward(_climb_pitch, 0.0, delta * 7.0)
	if not _engage_player(delta) and not (state == &"inside" and _engage_engineer(delta)):
		match state:
			&"incoming":
				_follow_entry(delta)
			&"front":
				_seek_front(delta)
			&"approach":
				_approach_wall(delta)
			&"cross":
				_cross_wall(delta)
			&"climb":
				_climb(delta)
			&"ledge":
				_ledge(delta)
			&"drop":
				_drop(delta)
			&"inside":
				_attack_core(delta)
			&"ramp":
				_attack_platform(delta)
	_step_on_surface(step_origin)

func _land_from_transport(delta: float) -> void:
	if state == &"transport_fall":
		velocity.y -= 18.0 * delta
		move_and_slide()
		if not is_on_floor():
			return
		state = &"transport_stun"
		_game.sound.emit_event(&"carry_drop", global_position + Vector3.UP * 0.13, 0.67)
		velocity = Vector3.ZERO
		return
	_landing_stun = maxf(0.0, _landing_stun - delta)
	if _landing_stun > 0.0:
		return
	_resume_ground_assault()

func _resume_ground_assault() -> void:
	state = &"front" if global_position.z >= AsterTerrain.FRONT_Z else &"inside"
	if global_position.y > AsterTerrain.surface_height(global_position.x, global_position.z) + 0.6:
		var floor_hit := AsterArt.ray(get_world_3d(), global_position + Vector3.UP * 0.25, global_position + Vector3.DOWN * 0.28, AsterArt.SOLID)
		if not floor_hit.is_empty():
			var section := AsterArt.hit_target(floor_hit.collider) as AsterStructure
			if section != null and not section.is_core:
				wall = section
				state = &"ledge"

func _step_on_surface(previous: Vector3) -> void:
	var climbing := state == &"climb"
	var on_rampart := climbing or state == &"ledge" or state == &"ramp"
	if state == &"drop" or (not is_on_floor() and not on_rampart):
		return
	var distance := previous.distance_to(global_position)
	if distance < 0.003:
		return
	_step_travel += distance
	var stride := 0.92 if climber else 0.79
	if _step_travel < stride:
		return
	_step_travel -= stride
	_step_side = -_step_side
	var contact := global_position + global_basis.x * (_step_side * 0.33)
	if climbing:
		contact -= global_basis.z * 0.44
	_game.sound.bug_step(contact, on_rampart or global_position.y > AsterTerrain.surface_height(global_position.x, global_position.z) + 0.20, kind, self)

func _follow_entry(delta: float) -> void:
	var goal := _entry[_entry_index]
	if AsterArt.horizontal(global_position - goal).length_squared() < 0.13:
		_entry_index += 1
		if _entry_index >= _entry.size():
			state = &"front"
		return
	_walk(goal, delta)

func _choose_wall(inner_only := false) -> AsterStructure:
	if global_position.z <= AsterTerrain.OUTWORK_BREACH_Z:
		_past_outwork = true
	elif global_position.z >= AsterTerrain.OUTWORK_APPROACH_Z + .5:
		_past_outwork = false
	var best := INF
	var chosen: AsterStructure
	var outside_outworks := not inner_only and not _past_outwork
	for section: AsterStructure in _game.walls:
		if section.is_outwork != outside_outworks and not (outside_outworks and section.is_gate):
			continue
		var cost := absf(section.global_position.x - global_position.x)
		if kind == Kind.SUPER_TANK and section.is_gate and section.gate_open and section.hp > 0.0:
			cost += 70.0
		if section.blocking:
			if climber:
				var mount: AsterTurret = section.support
				cost += -3.5 if is_instance_valid(mount) and mount.hp > 0.0 else 3.0
			else:
				cost += 7.0 + 3.5 * section.hp / section.max_hp
		if cost < best:
			best = cost
			chosen = section
	return chosen

func _seek_front(delta: float) -> void:
	_updated -= delta
	if not is_instance_valid(wall) or _updated <= 0.0:
		_updated = 0.44
		wall = _choose_wall()
	var point := AsterArt.horizontal(global_position)
	var depth := maxf(AsterTerrain.FRONT_APPROACH_Z - AsterTerrain.FRONT_Z, _wall_standoff())
	var ready_line := _wall_point(depth + _formation_offset.y)
	if point.distance_to(ready_line) < 0.38:
		state = &"approach"
		return
	_walk(_wall_waypoint(ready_line), delta)

func _wall_waypoint(goal: Vector3) -> Vector3:
	var at := global_position
	var forward_line := AsterTerrain.OUTWORK_APPROACH_Z + _formation_offset.y
	if wall.is_gate and at.z >= AsterTerrain.OUTWORK_BACK and absf(at.x) > 1.14:
		if at.z < forward_line - .24 and at.z >= AsterTerrain.OUTWORK_Z - .2:
			return Vector3(at.x, at.y, forward_line)
		return Vector3(clampf(goal.x, -.85, .85), at.y, at.z)
	if wall.is_outwork:
		return AsterTerrain.front_waypoint(at, goal, _formation_offset.y, maxf(AsterTerrain.FLANK_PASS_Z, AsterTerrain.OUTWORK_APPROACH_Z))
	return AsterTerrain.front_waypoint(at, goal, _formation_offset.y)

func _wall_point(depth: float) -> Vector3:
	var point := wall.global_position + wall.outward * depth + Vector3.RIGHT * _formation_offset.x
	var edge := 1.13 if wall.is_gate else AsterTerrain.FLANK_PASS_X
	point.x = clampf(point.x, -edge, edge)
	return point

func _approach_wall(delta: float) -> void:
	if not climber and wall.blocking:
		_updated -= delta
		if _updated <= 0.0:
			_updated = 0.44
			var entry := _choose_wall()
			if not entry.blocking:
				wall = entry
				state = &"front"
				return
	var outside := _wall_point(_wall_standoff() + _formation_offset.y)
	var distance := AsterArt.horizontal(global_position - outside).length()
	if distance > 0.20:
		_walk(_wall_waypoint(outside), delta)
		return
	if not wall.blocking:
		if wall.hp > 0.0 and not climber and not wall.gate_open:
			_hit(wall)
		state = &"cross"
	elif climber:
		state = &"climb"
	else:
		_turn(-wall.outward, delta)
		_stop(delta)
		_hit(wall)

func _cross_wall(delta: float) -> void:
	var inside := _wall_point(-AsterStructure.INSIDE_CLEARANCE)
	if wall.is_outwork:
		inside.z = AsterTerrain.MAIN_WALL_APPROACH
	if wall.blocking and (global_position - wall.global_position).dot(wall.outward) > -0.45:
		state = &"approach"
		return
	if AsterArt.horizontal(global_position - inside).length() <= 0.22:
		_past_outwork = true
		state = &"approach" if wall.is_outwork else &"inside"
		if wall.is_outwork:
			wall = _choose_wall(true)
		_updated = 0.0
		return
	if not climber and wall.hp > 0.0 and not wall.gate_open and not wall.blocking and global_position.distance_to(wall.global_position) < 1.2:
		_hit(wall)
	_walk(inside, delta)

func _climb(delta: float) -> void:
	if not wall.blocking:
		state = &"drop" if global_position.y > 0.2 else &"cross"
		return
	var face := _wall_point(0.89)
	var top := face + Vector3.UP * (wall.ceiling + 0.035)
	global_position = global_position.move_toward(top, _balance.climb_speed * _leg_speed_factor() * delta)
	_turn(-wall.outward, delta)
	_climb_pitch = lerpf(_climb_pitch, PI * 0.46, delta * 9.0)
	if global_position.distance_to(top) < 0.07:
		state = &"ledge"

func _ledge(delta: float) -> void:
	var turret: AsterTurret = wall.support
	if is_instance_valid(turret) and turret.hp > 0.0 and wall.blocking:
		_turn(-wall.outward, delta)
		_hit(turret)
		return
	var inside := _wall_point(-AsterStructure.INSIDE_CLEARANCE) + Vector3.UP * global_position.y
	if wall.is_outwork:
		inside.z = AsterTerrain.MAIN_WALL_APPROACH
	global_position = global_position.move_toward(inside, _speed * _leg_speed_factor() * delta)
	if global_position.distance_to(inside) < 0.10:
		if wall.is_outwork:
			var inner := _choose_wall(true)
			_past_outwork = true
			if inner.blocking:
				wall = inner
				state = &"climb"
				return
		state = &"drop"

func _drop(delta: float) -> void:
	global_position.y = move_toward(global_position.y, 0.035, delta * 6.2)
	_climb_pitch = move_toward(_climb_pitch, 0.0, delta * 6.0)
	if global_position.y <= 0.04:
		if (global_position - wall.global_position).dot(wall.outward) < 0.0:
			state = &"front" if wall.is_outwork else &"inside"
			_updated = 0.0
		else:
			state = &"approach"

func _attack_core(delta: float) -> void:
	if not climber and _find_nearby_platform():
		return
	var core: AsterStructure = _game.core
	var face := core.global_position + Vector3(clampf(global_position.x - core.global_position.x, -1.8, 1.8), 0, AsterStructure.CORE_HALF.z)
	var direction := AsterArt.horizontal(face - global_position)
	if direction.length() <= _melee_reach():
		_turn(direction, delta)
		_stop(delta)
		_hit(core)
	else:
		_walk(_game.path_past_warehouse(global_position, face + Vector3.BACK * 0.73), delta)

func _find_nearby_platform() -> bool:
	var found: AsterTurret
	var closest := 10.24
	for turret: AsterTurret in _game.turrets:
		if not turret.direct_ramp or not is_instance_valid(turret.wall) or turret.hp <= 0.0 or turret.rebuilding:
			continue
		var foot := AsterTerrain.ramp_point(turret.wall, AsterTerrain.RAMP_START)
		var distance := global_position.distance_squared_to(foot)
		if distance < closest and AsterArt.ray(get_world_3d(), hit_point(), foot + Vector3.UP * .55, AsterArt.SOLID).is_empty():
			found = turret
			closest = distance
	if found == null:
		return false
	_ramp_turret = found
	state = &"ramp"
	return true

func _attack_platform(delta: float) -> void:
	var mount := _ramp_turret.wall
	var depth := AsterTerrain.ramp_depth(mount, global_position)
	var foot := AsterTerrain.ramp_point(mount, AsterTerrain.RAMP_START)
	if _ramp_turret.hp <= 0.0 or _ramp_turret.rebuilding:
		if global_position.y < 0.08:
			state = &"inside"
			return
		_move_on_platform(mount, depth, AsterTerrain.RAMP_START, delta)
		return
	if global_position.y < 0.08 and AsterArt.horizontal(global_position - foot).length() > 0.20:
		_walk(foot, delta)
		return
	var station_depth := 1.36
	if depth > station_depth + 0.08:
		_move_on_platform(mount, depth, station_depth, delta)
	else:
		var target := _ramp_turret.attack_position()
		_turn(target - global_position, delta)
		if AsterArt.ray(get_world_3d(), hit_point(), target, AsterArt.SOLID).is_empty():
			_hit(_ramp_turret)

func _move_on_platform(mount: AsterStructure, depth: float, destination: float, delta: float) -> void:
	var point := AsterTerrain.ramp_point(mount, move_toward(depth, destination, _speed * _leg_speed_factor() * delta * 0.72))
	_turn(point - global_position, delta)
	global_position = point + Vector3.UP * 0.035
	velocity = Vector3.ZERO

func _engage_player(delta: float) -> bool:
	if _player_search_left <= 0.0:
		return false
	var player: AsterPlayer = _game.player
	var point := player.global_position if _player_visible else _last_seen_player
	var offset := point - global_position
	if absf(offset.y) > 1.55:
		return false
	offset.y = 0.0
	var distance := offset.length_squared()
	var on_platform := state in [&"ramp", &"ledge", &"climb", &"drop"]
	var reach := _melee_reach()
	if _player_visible and distance <= reach * reach and _can_see_player(reach + 1.1):
		_turn(offset, delta)
		if on_platform:
			velocity = Vector3.ZERO
		else:
			_stop(delta)
		_hit(player)
	elif on_platform or (not _player_visible and distance < 0.30):
		return false
	else:
		_walk(point, delta)
	return true

func _engage_engineer(delta: float) -> bool:
	if kind != Kind.GROUND and kind != Kind.CLIMBER:
		return false
	var robot: Node3D = _game.closest_support(global_position, ENGINEER_NOTICE_RANGE)
	if robot == null or absf(robot.global_position.y - global_position.y) > 1.2:
		return false
	if not AsterArt.ray(get_world_3d(), hit_point(), robot.attack_position(), AsterArt.SOLID | AsterArt.ACCESS).is_empty():
		return false
	var reach := _melee_reach()
	if global_position.distance_squared_to(robot.global_position) <= reach * reach:
		_turn(robot.global_position - global_position, delta)
		_stop(delta)
		_hit(robot)
	else:
		_walk(robot.global_position, delta)
	return true

func _melee_reach() -> float:
	return ATTACK_REACH

func _wall_standoff() -> float:
	return 1.02

func _hit(target_node: Node) -> void:
	_attack_contact = true
	if _attack_target == target_node:
		if _windup_left > 0.0:
			return
		_attack_target = null
		_strike_left = STRIKE_TIME
		var power := _power * _balance.claw_damage_factor if _tail_disabled else _power
		target_node.damage(power, _balance.melee_penetration)
		var contact := hit_point() - global_basis.z * 0.67
		var section := target_node as AsterStructure
		if section != null and not section.is_core:
			var local_contact := section.to_local(contact)
			var outside := section.to_local(global_position).z >= AsterStructure.WALL_CENTER
			local_contact.x = clampf(local_contact.x, -AsterStructure.WALL_LENGTH * 0.5, AsterStructure.WALL_LENGTH * 0.5)
			local_contact.z = AsterStructure.OUTER_FACE if outside else AsterStructure.OUTER_FACE - AsterStructure.WALL_DEPTH
			if section.is_gate:
				local_contact.z = AsterStructure.GATE_PANEL_DEPTH * (0.5 if outside else -0.5)
			contact = section.to_global(local_contact)
		var on_player := target_node is AsterPlayer
		var cue := AsterSound.BugCue.PLAYER_HIT if on_player else AsterSound.BugCue.STRUCTURE_HIT
		if section != null and (section.is_gate or section.is_core):
			_game.sound.emit_event(&"impact_metal", contact, 1.0, 1.0, Vector3.ZERO, self)
		elif target_node is AsterTurret or target_node is AsterAmmoDrone or target_node is AsterEngineer:
			_game.sound.emit_event(&"impact_metal", contact, 1.0, 1.0, Vector3.ZERO, self)
		else:
			_game.sound.bug_cue(cue, contact, kind, self)
		_game.audio_contact(kind)
		if not on_player:
			_game.dust.impact(contact)
		return
	if _attack_target != null:
		_attack_target = null
		_windup_left = 0.0
	if _attack > 0.0:
		return
	_attack_target = target_node
	_windup_left = WINDUP_TIME
	_attack = maxf(_balance.bug_attack_period, WINDUP_TIME + STRIKE_TIME)
	_game.sound.bug_cue(AsterSound.BugCue.WINDUP, hit_point(), kind, self)

func _stop(delta: float) -> void:
	_walk(global_position, delta)

func _walk(point: Vector3, delta: float) -> void:
	var at := global_position
	var offset := AsterArt.horizontal(point - at)
	var confined := state == &"incoming" and _entry_index < _confined_entry_points
	var can_detour := at.z > AsterTerrain.FRONT_APPROACH_Z and not confined and offset.length_squared() > 0.8
	if _detour_index < _detour.size() and (not can_detour or AsterArt.horizontal(point - _detour_goal).length_squared() > 16.0):
		_detour_index = _detour.size()
	if _detour_index < _detour.size():
		offset = AsterArt.horizontal(_detour[_detour_index] - at)
		if offset.length_squared() < 0.20:
			_detour_index += 1
			offset = AsterArt.horizontal((_detour[_detour_index] if _detour_index < _detour.size() else point) - at)
	var direction := offset.normalized()
	var speed_now := minf(_speed * _leg_speed_factor(), offset.length() / delta)
	var stagger := smoothstep(0.48, 1.85, offset.length())
	var gait := direction
	if not confined and _detour_index >= _detour.size() and stagger > 0.0 and state in [&"incoming", &"front", &"approach", &"inside"]:
		gait = direction.lerp(_game.assault.spacing_velocity(self, direction), stagger)
	velocity.x = gait.x * speed_now
	velocity.z = gait.z * speed_now
	if not is_on_floor():
		velocity.y -= 18.0 * delta
	_turn(gait, delta)
	move_and_slide()
	if can_detour and (global_position - at).dot(direction) < speed_now * delta * 0.38:
		_rock_block_time += delta
		if _rock_block_time >= 0.40:
			_rock_block_time = -0.72
			_replan_around_rock(point, direction)
	else:
		_rock_block_time = 0.0

func _replan_around_rock(goal: Vector3, direction: Vector3) -> void:
	for index in range(get_slide_collision_count()):
		var contact := get_slide_collision(index)
		var body := contact.get_collider() as StaticBody3D
		if body == null:
			continue
		var normal := contact.get_normal()
		var is_rock := (body.collision_layer & AsterArt.SPAWN_SCREEN) != 0 or body.has_meta(&"assault_rock")
		var steep_slope := body.name == &"CanyonWalkableSurface" and normal.y < 0.71
		if not is_rock and not steep_slope:
			continue
		normal = AsterArt.horizontal(normal).normalized()
		if normal.dot(direction) >= -0.12:
			continue
		var path: PackedVector3Array = _game.assault.rock_detour(global_position, goal, normal, _rock_clearance())
		if not path.is_empty():
			_detour = path
			_detour_index = 0
			_detour_goal = goal
			return

func _rock_clearance() -> float:
	return 0.63

func _leg_speed_factor() -> float:
	return 1.0 - _leg_damage * _balance.leg_speed_loss

func _turn(direction: Vector3, delta: float) -> void:
	if direction.length_squared() > 0.0001:
		rotation.y = rotate_toward(rotation.y, atan2(-direction.x, -direction.z), 10.0 * delta)

func _update_pose(delta: float) -> void:
	var moving := velocity.length_squared() > 0.3 or state == &"climb" or state == &"ledge" or state == &"ramp"
	var step := AsterArt.horizontal(get_position_delta()).length() if kind == Kind.GROUND else 0.0
	if kind == Kind.GROUND:
		_stride_phase = fmod(_stride_phase + step / 1.36, 1.0)
		_stride_weight = move_toward(_stride_weight, smoothstep(0.20, 1.95, step / delta), delta * 7.0)
	_phase += delta * (15.2 if moving else 4.2)
	var bob := 0.038 if moving else 0.009
	if kind == Kind.GROUND:
		bob = lerpf(.008, .028, _stride_weight)
	_chassis_lift = lerpf(_chassis_lift, bob, minf(1.0, delta * 9.0))
	var windup := smoothstep(0.0, 1.0, 1.0 - _windup_left / WINDUP_TIME) if _attack_target != null else 0.0
	var strike := smoothstep(0.0, 1.0, _strike_left / STRIKE_TIME)
	var flinch := _flash / 0.16
	var slope_tilt := Vector2.ZERO
	if is_on_floor() and state != &"climb" and absf(_climb_pitch) < 0.16:
		var up := global_basis.transposed() * get_floor_normal()
		slope_tilt = Vector2(atan2(up.z, up.y), -atan2(up.x, up.y)).limit_length(0.59)
	_ground_tilt = _ground_tilt.lerp(slope_tilt, minf(1.0, delta * 8.5))
	var heave := cos(_phase * 2.0)
	var sway := sin(_phase)
	if kind == Kind.GROUND:
		heave = lerpf(heave, cos(_stride_phase * TAU * 2.0), _stride_weight)
		sway = lerpf(sway, sin(_stride_phase * TAU), _stride_weight)
	_look.position = Vector3(0.0, heave * _chassis_lift + windup * 0.086,
		windup * 0.11 - strike * 0.23)
	_look.rotation.x = _climb_pitch + _ground_tilt.x + windup * 0.19 - strike * 0.28
	_look.rotation.z = _ground_tilt.y + sway * _chassis_lift * 0.87
	if kind == Kind.GROUND:
		_look.position += _hit_recoil * flinch * .062
		_look.rotation.z += _hit_recoil.x * flinch * .11
	else:
		_look.position.z += flinch * .06
		_look.rotation.z += sin(_phase) * flinch * .065
	_tail.rotation = Vector3(0.04 + windup * 0.20 - strike * 0.27 + cos(_phase) * (0.071 if moving else 0.028),
		sin(_phase * 0.62) * 0.095, -sin(_phase) * 0.058)
	_sting.rotation.x = -0.063 - windup * 0.18 + strike * 0.29 + sin(_phase - 0.58) * 0.091
	_pose_jaws(windup, strike)
	if state == &"carried":
		_tail.rotation.x += .54
		_tail.rotation.z += .99
		_sting.rotation.x -= .32
	if kind == Kind.GROUND:
		_pose_tripods(windup, strike)
		return
	for index in range(_legs.size()):
		var side := -1.0 if index < 3 else 1.0
		var leg := _legs[index]
		var socket := index % 3
		var phase := _phase + (0.0 if side < 0.0 else PI)
		if socket == 0:
			var stride := 0.13 if moving else 0.026
			leg.rotation = Vector3(0.055 + windup * 0.58 - strike * 0.49 + sin(phase) * stride,
				side * (0.045 + windup * 0.44 - strike * 0.30), side * (maxf(0.0, cos(phase)) * stride - windup * 0.18))
		else:
			phase += 2.66 if socket == 2 else 0.0
			var stride := 0.35 if moving else 0.024
			var sweep := side * (0.12 if socket == 1 else -0.44)
			leg.rotation = Vector3(stride * sin(phase), sweep + side * sin(phase) * stride * 0.21,
				side * maxf(0.0, cos(phase)) * stride * 0.57)

func _pose_tripods(windup: float, strike: float) -> void:
	const STANCE := 0.61
	const REST_YAW := [0.045, 0.12, -0.44]
	for index in range(_legs.size()):
		var side := -1.0 if index < 3 else 1.0
		var socket := index % 3
		var phase := fposmod(_stride_phase + (0.50 if index % 2 == 0 else 0.0), 1.0)
		var swing := clampf((phase - STANCE) / (1.0 - STANCE), 0.0, 1.0)
		var sweep := lerpf(-1.0, 1.0, minf(1.0, phase / STANCE)) - 2.0 * smoothstep(0.0, 1.0, swing)
		var lift := sin(PI * swing) * _stride_weight
		var rest: float = REST_YAW[socket]
		var excursion := sweep * _stride_weight
		var pitch := excursion * .055
		var yaw := side * (rest - excursion * .46)
		var roll := side * lift * .19
		if socket == 0:
			pitch += 0.055 + windup * 0.58 - strike * 0.49
			yaw += side * (windup * 0.44 - strike * 0.30)
			roll -= side * windup * .18
		_legs[index].rotation = Vector3(pitch, yaw, roll)
