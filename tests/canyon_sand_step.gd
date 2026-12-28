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
var batch := "--batch" in OS.get_cmdline_user_args()

# Preserve the two-body comparison. Keep the reference outside the grid,
# and fill the remaining slots with stationary, distant neighbours.
func _prepare(walker: AsterBug) -> void:
	if not batch:
		return
	if walker._spacing_slot < 0:
		var points := PackedVector3Array()
		var ids := PackedInt64Array()
		var flags := PackedByteArray()
		for i in 256:
			points.append(Vector3(1000 + i * 3, 0, 0))
			ids.append(i + 1)
			flags.append(0)
		points[0] = walker.global_position
		ids[0] = walker.get_instance_id()
		assault._spacing_points = points
		walker._track_spacing(points, 0)
		assault._spacing_epoch = assault._spacing.rebuild(points, ids, flags, AsterAssault.CELL_SIZE, AsterAssault.SPACING, AsterAssault.TANK_SPACING)
	assault._spacing.prepare_walks(assault._spacing_points, assault._spacing_epoch)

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
	if batch:
		var sand: AsterRedCanyon.SandStep = game.get_meta(AsterRedCanyon.SAND_STEP)
		assault._sand_ready = assault._spacing.set_sand(sand.faces)
		_check(assault._sand_ready, "real collision triangles loaded")
	await _pair(0., 36., Kind.GROUND)
	await _pair(12., 36., Kind.SHOOTER)
	await _pair(20., 63., Kind.GROUND)
	await _pair(12., 45., Kind.GROUND, Vector3.BACK)
	if batch:
		# Cross the Wadi pocket from both directions, including the old HQ-10 fault.
		await _pair(-34.45, 133., Kind.GROUND)
		await _pair(-34.45, 125., Kind.SHOOTER, Vector3.BACK)
	await _barrier(-12., false)
	await _barrier(20., true)
	if batch:
		print("BATCH ", assault.ground_counters(), " ", assault._spacing.counters())
		var counts := assault._spacing.counters()
		_check(assault.sand_applied > 0 and counts.sand_reused > 0 and counts.parallel_batches > 0, "parallel support was applied")
		# Reconfirm the four buried starts captured by HQ-10, using the
		# true upper normal, so the slope gate cannot mask the fault.
		var walker := _spawn(-34.45, 129., Kind.GROUND)
		var contact := KinematicCollision3D.new()
		var recorded := [
			[9702, 1502718501625, Vector3(-34.47371, 2.519006, 129.0624), Vector3(-34.45164, 2.510421, 129.0075)],
			[9702, 1974862936896, Vector3(-34.47371, 2.519004, 129.0624), Vector3(-34.45164, 2.510424, 129.0075)],
			[9702, 2224373704899, Vector3(-34.47519, 2.513211, 129.0508), Vector3(-34.45244, 2.510998, 128.9954)],
			[9703, 1502718501625, Vector3(-34.45164, 2.510421, 129.0075), Vector3(-34.42766, 2.510643, 128.948)],
		]
		for row in recorded:
			walker.global_position = row[2]
			_prepare(walker)
			var from := walker.global_transform
			from.origin.y += .5
			_check(walker.test_move(from, Vector3.DOWN, contact, walker.safe_margin), "Wadi upper support")
			var motion: Vector3 = row[3] - row[2]
			motion.y = 0.
			var plan := assault._spacing.sand_step(0, walker.get_instance_id(), row[2], motion, contact.get_normal(), walker.generation)
			_check(plan.z.x == 0. and plan.z.y == 1., "full slide for buried Wadi start")
		_guard_batch()
	current_scene = null
	game.queue_free()
	for tick in 6:
		await process_frame
		OS.delay_msec(20)
	print("SAND STEP failures=", failures)
	quit(int(failures != 0))

func _guard_batch() -> void:
	var solver := assault._spacing
	# A level synthetic patch isolates validity checks from terrain curvature.
	var a := Vector3(-5, 0, -5)
	var b := Vector3(-5, 0, 5)
	var c := Vector3(5, 0, 5)
	var d := Vector3(5, 0, -5)
	_check(solver.set_sand(PackedVector3Array([a,b,c,a,c,d])), "flat fixture")
	var at := Vector3(0, -.014, 0)
	var goal := at + Vector3.FORWARD * 4.
	var motion := Vector3.FORWARD * .05
	var points := PackedVector3Array([at, at + Vector3(.3, 0, -.7)])
	var epoch := solver.rebuild(points, PackedInt64Array([7,8]), PackedByteArray([0,0]), 2., 1.68, 3.)
	solver.walk(points, epoch, 0, 7, at, goal, 0.)
	var next := solver.sand_step(0, 7, at, motion, Vector3.UP, 1, 3., DT)
	_check(next.z.x == 1., "first contact")
	points[0] = next.x
	var prepared: int = solver.counters().sand_prepared
	solver.prepare_walks(points, epoch)
	_check(solver.counters().sand_prepared == prepared + 1, "live prediction")
	points[1] = Vector3.INF
	var plan := solver.walk(points, epoch, 0, 7, next.x, goal, 0.)
	_check(plan.y == Vector3.FORWARD, "neighbour died before application")
	_check(solver.sand_step(0, 7, next.x, motion, Vector3.UP, 2).z.x == 0., "changed generation")
	_check(solver.sand_step(0, 8, next.x, motion, Vector3.UP, 2).z.x == 0., "reassigned slot")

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
		_prepare(walker)
		var previous := walker.global_position
		var old_phase := walker._stride_phase
		var before := Time.get_ticks_usec()
		walker._walk(goal, DT)
		var middle := Time.get_ticks_usec()
		# The reference must not steer away from its own comparison twin.
		var epoch := assault._spacing_epoch
		if batch:
			assault._spacing_epoch = -1
		reference._walk(goal, DT)
		assault._spacing_epoch = epoch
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
		_prepare(bug)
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
		_prepare(bug)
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
		_prepare(bug)
		bug._walk(goal, DT)
		resumed = resumed or bug._sand_normal != Vector3.ZERO
	_check(resumed and origin.z - bug.global_position.z > .8, "released lane resumes through former blocker")
	bug.begin_carry()
	_check(not bug._step_on_sand(bug.global_position, DT), "carried walker")
	bug.release_from_transport(Vector3.DOWN, .3)
	_check(not bug._step_on_sand(bug.global_position, DT), "falling walker")
