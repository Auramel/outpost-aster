extends "res://tests/canyon_sand_step.gd"

func _run() -> void:
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	assault = game.assault
	game.set_physics_process(false)
	assault.set_physics_process(false)
	await physics_frame
	var eager := _spawn(0.,36.,Kind.GROUND)
	var deferred := _spawn(0.,36.,Kind.GROUND)
	for bug in [eager,deferred]:
		bug._phase = 2.
		bug._stride_phase = .2
		bug._sand_normal = Vector3.UP
	if batch:
		deferred._detach_shell()
	var contacts := 0
	var pending := 0
	for tick in 240:
		deferred.set_physics_process(true)
		for bug in [eager,deferred]:
			if batch:
				bug.global_position += Vector3(.001,0,-.05)
				bug.rotation.y += .017
			bug.velocity = Vector3(0.,0.,-3.)
			bug._sand_stride = .05
			bug._strike_left = .09 if tick % 13 < 4 else 0.
			bug._windup_left = .11 if tick % 23 < 6 else 0.
			bug._attack_target = game.player
			bug.state = &"carried" if tick >= 80 and tick < 96 else &"front"
			bug._update_pose(DT)
		pending += int(deferred._pending_joints)
		_check(eager._direct_area.global_transform == deferred._direct_area.global_transform,"area at %d" % tick)
		if tick < 96 or tick % 8 == 7:
			var p := eager.hit_point() + Vector3(0.,.26 * sin(tick),.41 * cos(tick))
			var a := eager.direct_contact(p + Vector3.LEFT*3.,p + Vector3.RIGHT*3.)
			var b := deferred.direct_contact(p + Vector3.LEFT*3.,p + Vector3.RIGHT*3.)
			contacts += int(not a.is_empty())
			_check(a.get("position") == b.get("position") and a.get("organ") == b.get("organ"), "impact %d" % tick)
			for i in eager._parts.size():
				_check(eager._parts[i].visual.global_transform == deferred._parts[i].visual.global_transform,"joint %d" % tick)
		if tick in [17,103,170]:
			for bug in [eager,deferred]:
				bug.damage(2.,Vector3.INF,Vector3.UP,INF,1,true)
			_check(eager.hp == deferred.hp and eager._leg_damage == deferred._leg_damage,"organ damage")
	_check(pending == 240 and contacts > 0,"deferred branch exercised")
	current_scene = null
	game.queue_free()
	for i in 6:
		await process_frame
	print("ASTER JOINTS pending=",pending," contacts=",contacts," failures=",failures)
	quit(int(failures > 0))
