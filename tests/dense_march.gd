extends "res://tests/canyon_sand_step.gd"

# --headless --fixed-fps 60 --script res://tests/dense_march.gd -- --automated
# Freeze the grid and exercise one real pair with and without its high-count
# flag. The independent spacing probe drives the actual population threshold.
const RATE := AsterBalance.MARCH_FAST
const TICKS := 104

func _run() -> void:
	seed(723)
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-dense-march-%d.cfg" % OS.get_process_id())
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	assault = game.assault
	game.set_physics_process(false)
	assault.set_physics_process(false)
	game.player.alive = false
	await physics_frame
	await physics_frame
	_check(Engine.physics_ticks_per_second == 60, "requires 60 Hz")
	_check(not assault._dense_march, "small roster uses native accelerated march")
	await _march_pair(-4., 396., Kind.GROUND, false)
	assault._dense_march = true
	await _march_pair(-4., 396., Kind.GROUND, true)
	await _march_pair(50., 278., Kind.GROUND, true)
	await _march_pair(64., 318., Kind.GROUND, true)
	await _march_pair(18., 504., Kind.SHOOTER, true)
	await _march_pair(-48., 578., Kind.GROUND, true)
	await _march_obstacle(46., false)
	await _march_obstacle(54., true)
	current_scene = null
	game.queue_free()
	for tick in 6:
		await process_frame
		OS.delay_msec(20)
	print("DENSE MARCH failures=", failures)
	quit(int(failures != 0))

func _marcher(x: float, z: float, family: AsterBug.Kind) -> AsterBug:
	var bug := _spawn(x, z, family)
	bug.set_entry_path(PackedVector3Array([bug.global_position + Vector3.FORWARD * 24.]))
	bug._march_exit_z = z + 40.
	bug.march_scale = RATE
	return bug

func _march_pair(x: float, z: float, family: AsterBug.Kind, dense: bool) -> void:
	var walker := _marcher(x, z, family)
	var reference := _marcher(x, z, family)
	reference._sand = null
	var contact := KinematicCollision3D.new()
	var hits := 0
	var max_error := 0.0
	var max_support_error := 0.0
	var max_stride_error := 0.0
	var us := [0, 0]
	for tick in TICKS:
		await physics_frame
		var previous := walker.global_position
		var old_phase := walker._stride_phase
		var start := Time.get_ticks_usec()
		walker._follow_entry(DT)
		var middle := Time.get_ticks_usec()
		reference._follow_entry(DT)
		us[1] += Time.get_ticks_usec() - middle
		us[0] += middle - start
		walker._update_pose(DT)
		reference._update_pose(DT)
		max_error = maxf(max_error, walker.global_position.distance_to(reference.global_position))
		if walker._sand_normal == Vector3.ZERO:
			continue
		hits += 1
		_check(walker.is_on_floor() and AsterBugMovementAudio._can_step(walker), "moving footsteps")
		if family == Kind.GROUND:
			var stride := AsterArt.horizontal(walker.global_position - previous).length()
			var advanced := fposmod(walker._stride_phase - old_phase + .5, 1.) - .5
			max_stride_error = maxf(max_stride_error, absf(advanced - stride / 1.36))
		var from := walker.global_transform
		from.origin.y += .05
		if walker.test_move(from, Vector3.DOWN * .1, contact, walker.safe_margin):
			var foot := from.origin + contact.get_travel()
			max_support_error = maxf(max_support_error, foot.distance_to(walker.global_position))
		else:
			_check(false, "unsupported capsule")
	_check((hits > 0) == dense, "unexpected accelerated step count")
	_check(max_support_error < .004, "floor error exceeds 4 mm")
	_check(max_stride_error < .0001, "wrong stride phase")
	_check(max_error <= (walker._speed * RATE * DT if dense else 0.), "march differs by more than a physics step")
	var eye := walker.global_position + Vector3.UP * 3.
	_check(not walker.direct_contact(eye, walker.global_position).is_empty(), "visual hit follows body")
	print("DENSE MARCH PAIR ", JSON.stringify({"start":[x,z], "kind":family, "dense":dense, "steps":TICKS,
		"open":hits, "max_error":max_error, "support_error":max_support_error, "phase_error":max_stride_error,
		"walk_us":us[0], "native_us":us[1]}))

func _march_obstacle(x: float, tank: bool) -> void:
	var walker := _marcher(x, 391., Kind.GROUND)
	for tick in 20:
		await physics_frame
		walker._follow_entry(DT)
	var origin := walker.global_position
	var obstacle: CollisionObject3D
	if tank:
		obstacle = _spawn(x + 6., origin.z - 2.2, Kind.TANK)
		obstacle.global_position = Vector3(x, AsterTerrain.surface_height(x, origin.z - 2.2) + .03, origin.z - 2.2)
	else:
		obstacle = AsterArt.collider(game, Vector3(4., 2., .06), origin + Vector3(0, .65, -.85), AsterArt.SOLID)
	obstacle.force_update_transform()
	var blocked := false
	for tick in 12:
		await physics_frame
		walker._follow_entry(DT)
		if walker._sand_normal == Vector3.ZERO:
			for i in walker.get_slide_collision_count():
				if walker.get_slide_collision(i).get_collider() == obstacle:
					blocked = true
	_check(blocked and origin.z - walker.global_position.z < .46, "missed tank" if tank else "missed thin wall")
	# Do not leave the first wall in the other test's lane at x=54.
	obstacle.global_position += Vector3.LEFT * 8.
	obstacle.force_update_transform()
	var resumed := false
	for tick in 15:
		await physics_frame
		walker._follow_entry(DT)
		resumed = resumed or walker._sand_normal != Vector3.ZERO
	print("BARRIER tank=",tank," resumed=",resumed," progress=",origin.z - walker.global_position.z," state=",walker.state," detour=",walker._detour_index,"/",walker._detour.size())
	_check(resumed and origin.z - walker.global_position.z > .8, "released lane failed")
