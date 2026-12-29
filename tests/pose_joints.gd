extends "res://tests/canyon_sand_step.gd"

# Compare the same R2 tracks in and out of a burst of physics ticks.
# Drive pose inputs explicitly so the twins do not steer away from each other.
class Walker extends AsterSpecialBug:
	func _move(_delta: float) -> void:
		_attack_contact = _attack_target != null

func _run() -> void:
	seed(723)
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	assault = game.assault
	game.set_physics_process(false)
	game.environment_audio.set_process(false)
	assault.set_physics_process(false)
	game.player.alive = false
	await physics_frame
	for family: AsterBug.Kind in [Kind.TANK, Kind.SUPER_TANK, Kind.RAM, Kind.CATAPULT, Kind.SHOOTER]:
		_twins(family)
	current_scene = null
	game.queue_free()
	for i in 6:
		await process_frame
	print("ASTER PLANTED JOINTS failures=", failures)
	quit(int(failures != 0))

func _actor(family: AsterBug.Kind) -> Walker:
	var bug := Walker.new()
	game.add_child(bug)
	bug.global_position = Vector3(0., 4., 65.)
	bug.setup(game, family, Vector2.ZERO)
	if family == Kind.SUPER_TANK:
		# The test drives the windup without running _crush().
		bug._rock = AsterFaunaModels.attach(Kind.CATAPULT, bug._look, &"Rock", &"crusher_rock", Vector3.ZERO,
			Vector3.ONE * (AsterBugProjectile.ROCK_SCALE / bug._tank_scale))
	bug.set_physics_process(false)
	bug._track_spacing(PackedVector3Array([bug.global_position]), 0)
	bug._phase = 2.
	return bug

func _same(a: Walker, b: Walker, tick: int) -> void:
	_check(not b._pending_joints, "read did not flush %s %d" % [a.kind, tick])
	for i in a._parts.size():
		var lhs := a._parts[i].visual
		var rhs := b._parts[i].visual
		_check(lhs.global_transform == rhs.global_transform and lhs.visible == rhs.visible,
			"kind %s tick %d part %d" % [a.kind, tick, i])
	if a.kind == Kind.SUPER_TANK:
		_check(a._rock.global_transform == b._rock.global_transform, "throw %d" % tick)
	if a.kind == Kind.CATAPULT:
		_check(a._scoop_socket.global_transform == b._scoop_socket.global_transform, "scoop %d" % tick)
	if a.kind == Kind.RAM:
		_check(a._prow.transform == b._prow.transform, "prow %d" % tick)

func _twins(family: AsterBug.Kind) -> void:
	var a := _actor(family)
	var b := _actor(family)
	b.set_physics_process(true)
	var pending := 0
	var hits := 0
	for tick in 160:
		assault._dense_march = tick >= 8 and tick != 129
		for bug: Walker in [a, b]:
			bug.global_position += Vector3(.001, 0., -.05)
			bug.rotation.y += .017
			bug.velocity = Vector3.FORWARD * 3.
			bug._sand_normal = Vector3(.14, 1., -.1).normalized()
			bug._sand_stride = .05
			bug._flash = .1 if tick % 13 == 3 else 0.
			bug.state = &"incoming"
			bug._attack_target = game.player if tick >= 34 and tick < 40 else null
			bug._windup_left = .1 if bug._attack_target != null else 0.
			bug._melee_strike = tick >= 40 and tick < 46
			bug._strike_left = .12 if bug._melee_strike else 0.
			if tick >= 60 and tick < 72:
				bug.velocity = Vector3.ZERO
				match family:
					Kind.RAM:
						bug.state = &"dig" if tick < 64 else (&"ram_windup" if tick < 68 else &"ram_charge")
						bug._action_left = .2
					Kind.CATAPULT:
						bug.state = &"catapult_dig" if tick < 66 else &"catapult_throw"
						bug._action_left = .18
					Kind.SUPER_TANK:
						bug._throw_left = .14
					Kind.SHOOTER:
						bug.state = &"shooter_aim"
						bug._action_left = .15
			else:
				bug._throw_left = 0.
			bug._physics_process(DT)
		_check(a._pose_clip == b._pose_clip and a._pose_time == b._pose_time, "clip %d" % tick)
		_check(a._direct_area.global_transform == b._direct_area.global_transform, "proxy %d" % tick)
		if b._pending_joints:
			pending += 1
		if family != Kind.SHOOTER:
			_check(b._pending_joints == (assault._dense_march and b._pose_clip != null), "dense support only %d" % tick)
			if not b._pending_joints:
				_same(a, b, tick)
		if tick == 83:
			for bug: Walker in [a, b]:
				bug.damage(1., Vector3.INF, Vector3.UP, INF, 0)
			_same(a, b, tick)
		elif tick == 93 and family == Kind.RAM:
			for bug: Walker in [a, b]:
				_check(bug._burrow(DT), "begin dig")
			_same(a, b, tick)
		elif tick == 107 and family != Kind.SHOOTER:
			a._update_pose(DT)
			b._update_pose(DT)
			_same(a, b, tick)
		elif tick == 159:
			for bug: Walker in [a, b]:
				bug.damage(bug.hp + 10., Vector3.INF, Vector3.UP, INF)
			_check(a.hp == 0. and b.hp == 0., "death")
			_same(a, b, tick)
		elif tick % 16 == 7:
			b._process(DT)
			_same(a, b, tick)
		elif tick % 16 == 0:
			var center := a._shell.to_global(a._shell.get_aabb().get_center())
			var ray := Vector3.RIGHT * 5.
			var first := a.direct_contact(center - ray, center + ray)
			var second := b.direct_contact(center - ray, center + ray)
			hits += int(not first.is_empty())
			_check(first.get("position") == second.get("position") and first.get("organ") == second.get("organ"), "impact %d" % tick)
			_same(a, b, tick)
	_check(pending > 100 and hits > 0, "deferred branch and contacts")
	for bug: Walker in [a, b]:
		bug.set_physics_process(false)
		bug._update_fall(DT)
	_same(a, b, 160)
	print("PLANTED kind=", family, " pending=", pending, " hits=", hits)
