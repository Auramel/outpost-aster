extends SceneTree

# --headless --fixed-fps 60 --script res://tests/canyon_sand_step.gd -- --automated
# Compare two real capsule bodies on the same triangles. Only the reference
# instance opts out of the open-ground shortcut. Neither collides with ENEMY.
const GAME := preload("res://scenes/outpost.tscn")
const Kind := AsterBug.Kind
const DT := 1.0 / 60.0
var game: Node
var assault: AsterAssault
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, description: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL sand ", description)

func _spawn(x: float, z: float, family: AsterBug.Kind) -> AsterBug:
	var at := Vector3(x, AsterTerrain.surface_height(x, z) + .05, z)
	var bug := assault.spawn_enemy(at, family)
	bug.set_physics_process(false)
	bug.state = &"front"
	return bug

func _run() -> void:
	seed(723)
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-sand-%d.cfg" % OS.get_process_id())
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
	_check(game.has_meta(AsterRedCanyon.SAND_STEP), "authored sand collision bodies registered")
	await _pair(0., 36., Kind.GROUND)
	await _pair(12., 36., Kind.SHOOTER)
	await _pair(20., 63., Kind.GROUND)
	await _pair(12., 45., Kind.GROUND, Vector3.BACK)
	await _barrier(-12., false)
	await _barrier(20., true)
	current_scene = null
	game.queue_free()
	for tick in 6:
		await process_frame
		OS.delay_msec(20)
	print("SAND STEP failures=", failures)
	quit(int(failures != 0))

func _pair(x: float, z: float, family: AsterBug.Kind, direction := Vector3.FORWARD) -> void:
	var walker := _spawn(x, z, family)
	var reference := _spawn(x, z, family)
	reference._sand = null
	var goal := walker.global_position + direction * 16.0
	var hits := 0
	var max_error := 0.0
	var max_support_error := 0.0
	var max_stride_error := 0.0
	var actual_us := 0
	var full_us := 0
	var contact := KinematicCollision3D.new()
	for i in 135:
		await physics_frame
		var previous := walker.global_position
		var old_phase := walker._stride_phase
		var before := Time.get_ticks_usec()
		walker._walk(goal, DT)
		var middle := Time.get_ticks_usec()
		reference._walk(goal, DT)
		full_us += Time.get_ticks_usec() - middle
		actual_us += middle - before
		walker._update_pose(DT)
		reference._update_pose(DT)
		max_error = maxf(max_error, walker.global_position.distance_to(reference.global_position))
		if walker._sand_normal == Vector3.ZERO:
			continue
		hits += 1
		_check(walker.is_on_floor() and AsterBugMovementAudio._can_step(walker), "grounded and eligible for footsteps")
		_check(AsterArt.horizontal(walker.get_real_velocity()).length() > AsterBugMovementAudio.MIN_STEP_SPEED, "native moving flag")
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
			_check(false, "capsule is above a gap")
	_check(hits > 0, "open sand used for kind %s" % family)
	_check(max_support_error < .004, "capsule height within 4 mm of independent sweep")
	_check(max_stride_error < .0001, "tripod phase follows actual displacement")
	_check(max_error <= walker._speed * DT, "march differs by more than one physics step")
	var eye := walker.global_position + Vector3.UP * 3.
	_check(not walker.direct_contact(eye, walker.global_position).is_empty(), "direct visual hit follows the body")
	print("SAND PAIR ", JSON.stringify({"kind":family, "start":[x,z], "direction_z":direction.z, "open_steps":hits, "steps":135,
		"max_error":max_error, "max_support_error":max_support_error, "max_stride_error":max_stride_error,
		"walk_us":actual_us, "reference_walk_us":full_us}))

func _barrier(x: float, tank: bool) -> void:
	var bug := _spawn(x, 35., Kind.GROUND)
	var goal := bug.global_position + Vector3.FORWARD * 12.
	var free_steps := 0
	for i in 23:
		await physics_frame
		bug._walk(goal, DT)
		free_steps += int(bug._sand_normal != Vector3.ZERO)
	_check(free_steps > 0, "walking on free sand before obstruction")
	var origin := bug.global_position
	var obstacle: CollisionObject3D
	if tank:
		var heavy := _spawn(x + 6., origin.z - 2.2, Kind.TANK)
		_check(heavy._sand == null and (heavy.collision_layer & AsterArt.TANK) != 0, "tank uses native motion")
		heavy.global_position = Vector3(x, AsterTerrain.surface_height(x, origin.z - 2.2) + .03, origin.z - 2.2)
		obstacle = heavy
	else:
		obstacle = AsterArt.collider(game, Vector3(4., 2., .06), origin + Vector3(0, .65, -.85), AsterArt.SOLID)
	obstacle.force_update_transform()
	var blocked := false
	for i in 16:
		await physics_frame
		bug._walk(goal, DT)
		if bug._sand_normal != Vector3.ZERO:
			continue
		for j in bug.get_slide_collision_count():
			if bug.get_slide_collision(j).get_collider() == obstacle:
				blocked = true
	_check(blocked and origin.z - bug.global_position.z < .46, "no bypass of live tank" if tank else "no bypass of thin wall")
	if not tank:
		var ray := AsterArt.ray(game.get_world_3d(), origin + Vector3.UP * .65, origin + Vector3(0, .65, -2.), AsterArt.SOLID)
		_check(ray.get("collider") == obstacle, "wall still blocks weapon rays")
	obstacle.global_position += Vector3.RIGHT * 8.
	obstacle.force_update_transform()
	var resumed := false
	for i in 15:
		await physics_frame
		bug._walk(goal, DT)
		resumed = resumed or bug._sand_normal != Vector3.ZERO
	_check(resumed and origin.z - bug.global_position.z > .8, "released lane resumes through former blocker")
	bug.begin_carry()
	_check(not bug._step_on_sand(bug.global_position, DT), "carried walker")
	bug.release_from_transport(Vector3.DOWN, .3)
	_check(not bug._step_on_sand(bug.global_position, DT), "falling walker")
