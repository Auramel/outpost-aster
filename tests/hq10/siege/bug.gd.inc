
# Diagnostic copy only. These counters contain no Object references.
static var _siege_ticks := 0
static var _siege_steps := 0
static var _siege_in_air := 0
static var _siege_external := 0
static var _siege_ramps := 0
static var _siege_support := 0
static var _siege_wall_segments := 0
static var _siege_max_step := 0.
static var _siege_max_dy := 0.
static var _siege_slides := 0
static var _siege_corrections := 0
static var _siege_damage_calls := 0
static var _siege_entries := 0
static var _siege_wall_z := -INF
var _siege_offset := Vector3.ZERO
var _siege_last := Vector3.INF
var _siege_last_tick := -1
var _siege_walk_target := Vector3.INF
var _siege_slide := false
var _siege_ramp := false
var _siege_windup_id := 0
var _siege_strike_tick := -1000000
var _siege_inside := false

func _siege_flag(code: String, origin: Vector3) -> void:
	get_tree().call("_siege_failure", code, [get_instance_id(), Kind.keys()[kind], state,
		str(origin), str(global_position), str(motion_goal)])

func _siege_start(at: Vector3) -> void:
	var now := Engine.get_physics_frames()
	if _siege_last_tick == now:
		_siege_flag("duplicate_actor_tick", at)
	elif _siege_last_tick >= 0 and now != _siege_last_tick + 1:
		_siege_flag("missed_actor_tick", at)
	_siege_last_tick = now
	if _siege_last != Vector3.INF and _siege_last != at:
		_siege_flag("unexplained_relocation", _siege_last)
	_siege_walk_target = Vector3.INF
	_siege_slide = false
	_siege_ramp = false

func _siege_external_step(before: Vector3, carried: bool) -> void:
	# A carrier sets its passenger's position. A super tank can shove the
	# same actor before or after its own tick. Neither is a second walk.
	if kind != Kind.GROUND:
		return
	if _siege_last != Vector3.INF and _siege_last != before:
		_siege_flag("unexplained_relocation", _siege_last)
	_siege_external += 1
	_siege_last = global_position
	if not carried and minf(before.z, global_position.z) <= _siege_wall_z and before != global_position:
		get_tree().call("_siege_segment", self, before, global_position)

func _siege_finish_step(at: Vector3, initial: StringName, delta: float) -> void:
	_siege_ticks += 1
	var pos := global_position
	_siege_last = pos
	if not pos.is_finite() or not velocity.is_finite() or not global_basis.is_finite():
		_siege_flag("nonfinite_body", at)
		return
	if absf(delta - 1./60.) > .000001:
		_siege_flag("wrong_delta", at)
	if initial == &"carried":
		_siege_in_air += 1
		if pos != at or not is_instance_valid(transport):
			_siege_flag("passenger_state", at)
		return
	if _siege_walk_target != Vector3.INF and _siege_walk_target != motion_goal:
		_siege_flag("lost_walk_goal", at)
	if state == &"incoming":
		if _entry_index < 0 or _entry_index >= _entry.size() or not _entry[_entry_index].is_finite():
			_siege_flag("lost_entry_route", at)
	elif state == &"approach" or state == &"cross" or state == &"ledge" or state == &"drop":
		# A destroyed wall is a valid route target even before it is rebuilt.
		if not is_instance_valid(wall):
			_siege_flag("lost_wall", at)
	elif state == &"return_to_transit":
		if _transit_index < 0 or _transit_index >= _transit_return.size():
			_siege_flag("lost_transit_route", at)
	elif state == &"ramp" and not is_instance_valid(_ramp_turret):
		_siege_flag("lost_ramp_target", at)
	elif state == &"inside" and not is_instance_valid(_game.core):
		_siege_flag("lost_core", at)
	if _attack_contact and _windup_left > 0. and not is_instance_valid(_attack_target):
		_siege_flag("lost_windup_target", at)
	# Body-local offsets are legitimate during ledge drops and transport.
	# Check the path actually taken, not the last stored sand normal.
	var d := pos - at
	var horizontal := d.x * d.x + d.z * d.z
	var maximum := _speed * maxf(1., march_scale) * delta + safe_margin * 2. + .0002
	if not _siege_slide and _siege_walk_target != Vector3.INF:
		# Native steering can add a lateral component to nominal speed.
		maximum = Vector2(velocity.x, velocity.z).length() * delta + .0002
	if _siege_ramp:
		_siege_ramps += 1
	elif _siege_slide:
		_siege_slides += 1
		if horizontal > maximum * maximum or absf(d.y) > floor_snap_length + maximum:
			# Jolt may recover an overlapping capsule, push it off a tank
			# or land a passenger. Its measured travel must explain the move.
			if d.distance_squared_to(get_position_delta()) > .000001:
				_siege_flag("unexplained_slide", at)
			else:
				_siege_corrections += 1
	else:
		if horizontal > maximum * maximum or absf(d.y) > (.11 if initial == &"drop" else .0751):
			_siege_flag("teleport", at)
		if _siege_walk_target != Vector3.INF and d != Vector3.ZERO:
			_siege_support += 1
			_siege_max_step = maxf(_siege_max_step, horizontal)
			_siege_max_dy = maxf(_siege_max_dy, absf(d.y))
			if not _sand_normal.is_finite() or _sand_normal.y < AsterRedCanyon.SandStep.MIN_UP:
				_siege_flag("bad_support_normal", at)
	# The capsule extends to y+0.015 at its lowest point. The survey is
	# only a gross fall guard, never a 4 mm support reference. Vertical
	# capsule accuracy is measured by the separate native shadow probe.
	if pos.z >= AsterTerrain.FLANK_PASS_Z and pos.z <= 590. and pos.y + .20 < AsterRedCanyon.height(pos.x, pos.z, -INF):
		_siege_flag("below_open_ground", at)
	if pos.y < -20. or absf(pos.x) > AsterTerrain.ARENA_EDGE or pos.z > AsterTerrain.FAR_EDGE or pos.z < -AsterTerrain.ARENA_EDGE:
		_siege_flag("outside_world", at)
	if minf(at.z, pos.z) <= _siege_wall_z and pos != at and not _siege_ramp and initial != &"ledge" and initial != &"drop":
		get_tree().call("_siege_segment", self, at, pos)
	var inside := pos.z < AsterTerrain.FLANK_PASS_Z and AsterAssault._in_base(self, pos)
	if inside and not _siege_inside:
		_siege_entries += 1
		get_tree().call("_siege_entry", self, pos)
	_siege_inside = inside
