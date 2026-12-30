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
		flags[0] = int(walker.is_tank())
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
		# Cross the original HQ-10 Wadi coordinates in both directions.
		await _pair(-34.45, 133., Kind.GROUND)
		await _pair(-34.45, 125., Kind.SHOOTER, Vector3.BACK)
	await _barrier(-12., false)
	await _barrier(20., true)
	if batch:
		assault._dense_march = true
		assault._spacing.reset_counters(true)
		for family: AsterBug.Kind in [Kind.CATAPULT, Kind.STORMCALLER, Kind.RAM, Kind.TANK, Kind.SUPER_TANK]:
			await _special_march(family)
		assault._dense_march = false
		print("BATCH ", assault.ground_counters(), " ", assault._spacing.counters())
		var counts := assault._spacing.counters()
		_check(assault.sand_applied > 0 and counts.sand_reused > 0 and counts.parallel_batches > 0, "parallel support was applied")
		# HQ-10 ground_points: retain XZ and the recorded vertical gap
		# (before.upper.delta_y_mm) below the capsule's upper support.
		# The Wadi floor has moved since those four starts were recorded.
		var walker := _spawn(-34.45, 129., Kind.GROUND)
		var contact := KinematicCollision3D.new()
		var recorded := [
			[9702, 1502718501625, Vector2(-34.47371, 129.0624), Vector2(-34.45164, 129.0075), 193.347692],
			[9702, 1974862936896, Vector2(-34.47371, 129.0624), Vector2(-34.45164, 129.0075), 193.348885],
			[9702, 2224373704899, Vector2(-34.47519, 129.0508), Vector2(-34.45244, 128.9954), 200.331211],
			[9703, 1502718501625, Vector2(-34.45164, 129.0075), Vector2(-34.42766, 128.948), 217.526913],
		]
		for row in recorded:
			var start: Vector2 = row[2]
			var finish: Vector2 = row[3]
			var label := "step=%d actor=%d" % [row[0], row[1]]
			var from := walker.global_transform
			from.origin = Vector3(start.x, AsterTerrain.surface_height(start.x, start.y) + .5, start.y)
			if not walker.test_move(from, Vector3.DOWN, contact, walker.safe_margin):
				_check(false, "Wadi upper support " + label)
				continue
			var normal := contact.get_normal()
			_check(walker._sand._sand.has(contact.get_collider_rid()) and normal.y >= AsterRedCanyon.SandStep.MIN_UP,
				"Wadi walkable upper support " + label)
			var at := Vector3(start.x, from.origin.y + contact.get_travel().y - row[4] * .001, start.y)
			walker.global_position = at
			_prepare(walker)
			var motion := Vector3(finish.x - start.x, 0., finish.y - start.y)
			var displaced: int = assault._spacing.counters().sand_codes.displaced
			var plan := assault._spacing.sand_step(0, walker.get_instance_id(), at, motion, normal, walker.generation)
			_check(plan.z.x == 0. and plan.z.y == 1. and assault._spacing.counters().sand_codes.displaced == displaced + 1,
				"full slide for buried Wadi start " + label)
		_guard_batch()
		_guard_grade()
		_guard_ram()
		await _guard_steep_side()
	current_scene = null
	game.queue_free()
	for tick in 6:
		await process_frame
		OS.delay_msec(20)
	print("SAND STEP failures=", failures)
	quit(int(failures != 0))

func _special_march(family: AsterBug.Kind) -> void:
	var walker := _spawn(-4., 396., family)
	var reference := _spawn(-4., 396., family)
	reference._sand = null
	# Twins must never block each other or affect the live tank probe.
	reference.collision_layer = 0
	reference.collision_mask &= ~AsterArt.TANK
	for body: AsterBug in [walker, reference]:
		body.state = &"incoming"
		body.rotation.y = .6
	if walker._sand_capsule.w != 0.:
		# Exercise a real approach's worth of writes and transform reads.
		var worst := 0.
		var rate := 10. if family == Kind.RAM else 2.
		for tick in 9600:
			var heading := Vector3(sin(tick * .18), 0., -1.)
			var expected := rotate_toward(walker.rotation.y, atan2(-heading.x, -heading.z), rate * DT)
			walker._turn(heading, DT)
			worst = maxf(worst, absf(angle_difference(expected, walker.rotation.y)))
			var effective_basis := walker.global_basis
			if tick % 60 == 0:
				_check(effective_basis.get_scale().is_equal_approx(Vector3.ONE), "unit scale after repeated turns")
		_check(worst < .00001, "turn rate preserved")
		walker.rotation.y = .6
	var goal := walker.global_position + Vector3.FORWARD * 16.
	var contact := KinematicCollision3D.new()
	var hits := 0
	var max_error := 0.
	var max_drift := 0.
	var max_live_error := 0.
	for tick in 104:
		await physics_frame
		_prepare(walker)
		var at_tick := walker.global_transform
		walker._walk(goal, DT)
		if walker.is_tank() and tick > 0:
			# Jolt casts against the start-of-step kinematic pose, even for
			# move_and_slide. Check the same snapshot on both paths, including
			# the tick immediately following a native step and the final one.
			var shape := walker._sand_capsule
			var pole := at_tick * Vector3(0, shape.z, shape.w - shape.y * .5)
			var axis := at_tick.basis.z * .2
			var ray := AsterArt.ray(game.get_world_3d(), pole - axis, pole + axis, AsterArt.TANK)
			if ray.get("collider") == walker:
				max_live_error = maxf(max_live_error, pole.distance_to(ray.position))
			else:
				max_live_error = INF
		var epoch := assault._spacing_epoch
		assault._spacing_epoch = -1
		reference._walk(goal, DT)
		assault._spacing_epoch = epoch
		max_drift = maxf(max_drift, walker.global_position.distance_to(reference.global_position))
		if walker._sand_normal == Vector3.ZERO:
			continue
		hits += 1
		var from := walker.global_transform
		from.origin.y += .05
		if walker.test_move(from, Vector3.DOWN * .1, contact, walker.safe_margin):
			var foot := from.origin + contact.get_travel()
			max_error = maxf(max_error, foot.distance_to(walker.global_position))
		else:
			_check(false, "unsupported special kind %s" % family)
	_check(hits > 0 and max_error < .004, "special support within 4 mm for kind %s" % family)
	_check(max_drift <= walker._speed * DT, "special march within one Jolt step for kind %s" % family)
	_check(max_live_error < .004, "published Jolt tank position within 4 mm for kind %s" % family)
	# Put a thin live blocker just ahead of the actual leading hemisphere.
	# ACCESS alone must stop the ram. The tank must ignore only its own RID.
	var at := walker.global_position
	var capsule := walker._sand_capsule
	var nose := capsule.y * .5 - capsule.w if capsule.w != 0. else capsule.x
	var layer := AsterArt.ACCESS if family == Kind.RAM else AsterArt.SOLID
	var wall := AsterArt.collider(game, Vector3(4., 3., .06), at + Vector3(0, .8, -nose - .10), layer)
	wall.force_update_transform()
	var blocked := false
	for tick in 10:
		await physics_frame
		_prepare(walker)
		walker._walk(goal, DT)
		for index in walker.get_slide_collision_count():
			if walker.get_slide_collision(index).get_collider() == wall:
				blocked = true
	_check(blocked and at.z - walker.global_position.z < .12, "special blocker kind %s" % family)
	print("SAND SPECIAL kind=", family, " open=", hits, " error=", max_error, " blocked=", blocked,
		" drift=", max_drift, " live_error=", max_live_error)
	wall.global_position += Vector3.RIGHT * 18.
	walker.global_position += Vector3.RIGHT * 18.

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
	_check(solver.sand_step(0, 7, next.x, motion, Vector3.UP, 2).z.x == 0., "repeated stale request")
	_check(solver.sand_step(0, 8, next.x, motion, Vector3.UP, 2).z.x == 0., "reassigned slot")
	solver.rebuild(points, PackedInt64Array([7,8]), PackedByteArray([0,0]), 2., 1.68, 3.)
	_check(solver.sand_step(0, 7, next.x, motion, Vector3.UP, 2).z.x == 1., "new snapshot admits new generation")

func _guard_grade() -> void:
	var solver := assault._spacing
	# A plane of slope .75 has up=(-.6,.8,0), between the new and old limits.
	for y: float in [.8, .74]:
		var up := Vector3(-sqrt(1. - y * y), y, 0.)
		var rise := -5. * up.x / y
		var a := Vector3(-5, -rise, -5)
		var b := Vector3(-5, -rise, 5)
		var c := Vector3(5, rise, 5)
		var d := Vector3(5, rise, -5)
		_check(solver.set_sand(PackedVector3Array([a,b,c,a,c,d])), "grade fixture")
		var at := Vector3(0., .521 / y - .535, 0.)
		solver.rebuild(PackedVector3Array([at]), PackedInt64Array([9]), PackedByteArray([0]), 2., 1.68, 3.)
		for dx: float in [-.05, .05]:
			var motion := Vector3(dx, 0., 0.)
			var step := solver.sand_step(0, 9, at, motion, up, 1, 3., DT)
			if y < .75:
				_check(step.z.x == 0., "steep grade refused")
				continue
			_check(step.z.x == 1. and step.x.x * dx > 0. and step.y.is_equal_approx(up)
				and absf((step.x - at).dot(up)) < .00001, "exact grade contact %s" % dx)
			var wrong := up.rotated(Vector3.UP, .05)
			_check(solver.sand_step(0, 9, at, motion, wrong, 1, 3., DT).z.x == 0., "mismatched grade normal")
			var storm := Vector4(.64, 1.54, .78, 0.)
			var special_at := Vector3(0., .641 / y - .65, 0.)
			_check(solver.sand_step(0, 9, special_at, motion, up, 1, 3., DT, storm).z.x == 0.,
				"nonstandard capsule keeps original grade limit")

func _guard_ram() -> void:
	var solver := assault._spacing
	var walker := _spawn(-4., 396., Kind.RAM)
	var capsule := walker._sand_capsule
	var at := Vector3(0., capsule.x + .001 - capsule.z, 0.)
	var points := PackedVector3Array([at])
	var id := walker.get_instance_id()
	var epoch := solver.rebuild(points, PackedInt64Array([id]), PackedByteArray([0]), 2., 1.68, 3.)
	var a := Vector3(-5, 0, -5)
	var b := Vector3(-5, 0, 5)
	var c := Vector3(5, 0, 5)
	var d := Vector3(5, 0, -5)
	for z: float in [-1.22, -.2]:
		# A narrow raised strip under either the offset nose or midsection.
		var e := Vector3(-.2, .4, z - .02)
		var f := Vector3(-.2, .4, z + .02)
		var g := Vector3(.2, .4, z + .02)
		var h := Vector3(.2, .4, z - .02)
		_check(solver.set_sand(PackedVector3Array([a,b,c,a,c,d,e,f,g,e,g,h])), "ram ridge fixture")
		var motion := Vector3.FORWARD * .05
		var forward := solver.sand_step(0, id, at, motion, Vector3.UP, walker.generation, 3., DT, capsule, 0.)
		_check(forward.z.x == 0., "ram rejects a ridge at %s" % z)
		var across := solver.sand_step(0, id, at, motion, Vector3.UP, walker.generation, 3., DT, capsule, PI * .5)
		_check((across.z.x == 1.) == (z < -1.), "ram uses actual facing at %s" % z)
		if z > -1.:
			continue
		# Prime the cache with two successful sideways passes. The second
		# must reuse the prepared result. On the third, only yaw changes.
		var goal := at + Vector3.FORWARD * 4.
		points[0] = at - motion * 2.
		var up := Vector3.UP
		for i in 3:
			var before := solver.counters()
			if i > 0:
				solver.prepare_walks(points, epoch)
				_check(solver.counters().sand_prepared == before.sand_prepared + 1, "prepared ram prediction")
			var plan := solver.walk(points, epoch, 0, id, points[0], goal, 0.)
			var yaw := 0. if i == 2 else PI * .5
			var result := solver.sand_step(0, id, points[0], plan.y * 3. * DT, up, walker.generation, 3., DT, capsule, yaw)
			var reused: int = solver.counters().sand_reused - before.sand_reused
			if i == 2:
				_check(result.z.x == 0. and reused == 0, "ram rejects a prepared step after turning")
			else:
				_check(result.z.x == 1. and reused == i, "ram sideways prediction %d" % i)
				points[0] = result.x
				up = result.y

func _guard_steep_side() -> void:
	# The rising inner edge has dx/dz=.009 against tan(yaw)≈.010.
	# Its extrusion produces an almost vertical side under the ram's belly.
	var yaw := .01
	var a := Vector3(-5, 0, -5)
	var b := Vector3(-5, 0, 5)
	var c := Vector3(5, 0, 5)
	var d := Vector3(5, 0, -5)
	var e := Vector3(.40505, .32, -.55)
	var f := Vector3(.41225, .12, .25)
	var g := f + Vector3.RIGHT * .2
	var h := e + Vector3.RIGHT * .2
	var basis := Basis(Vector3.UP, yaw)
	var side := basis.z.cross(e - f).normalized()
	_check(side.y > 0. and side.y < .01, "steep prism side fixture")
	var faces := PackedVector3Array([a,c,b,a,d,c,e,g,f,e,h,g])
	var solver := assault._spacing
	_check(solver.set_sand(faces), "inclined ridge fixture")
	# Place the very same triangles above the map for an independent Jolt
	# sweep. In both lanes the ridge remains inside the broad phase.
	var patch := StaticBody3D.new()
	patch.collision_layer = AsterArt.SOLID
	patch.position = Vector3.UP * 100.
	var mesh := ConcavePolygonShape3D.new()
	mesh.backface_collision = true
	mesh.set_faces(faces)
	var collider := CollisionShape3D.new()
	collider.shape = mesh
	patch.add_child(collider)
	game.add_child(patch)
	var walker := _spawn(-4., 396., Kind.RAM)
	var capsule := walker._sand_capsule
	var id := walker.get_instance_id()
	await physics_frame
	for x: float in [0., -.065]:
		var at := Vector3(x, capsule.x + .001 - capsule.z, 0.)
		var motion := Vector3.FORWARD * .05
		solver.rebuild(PackedVector3Array([at]), PackedInt64Array([id]), PackedByteArray([0]), 2., 1.68, 3.)
		var step := solver.sand_step(0, id, at, motion, Vector3.UP, walker.generation, 3., DT, capsule, yaw)
		var clear := x < 0.
		_check((step.z.x == 1.) == clear, "near-parallel ridge lane %s" % x)
		for point: Vector3 in [at, at + motion]:
			var from := Transform3D(basis, patch.global_position + point + Vector3.UP * .6)
			var contact := KinematicCollision3D.new()
			if not walker.test_move(from, Vector3.DOWN * .8, contact, walker.safe_margin) or contact.get_collider() != patch:
				_check(false, "independent ridge contact")
				continue
			var lift := .6 + contact.get_travel().y
			_check(absf(lift) < .004 if clear else lift > .03, "Jolt ridge lane %s lift %s" % [x, lift])
	patch.queue_free()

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
		if batch:
			var slot := walker._spacing_slot
			_check(slot >= 0 and walker._spacing_points[slot] == walker.global_position
				and assault._spacing_points[slot] == walker.global_position, "live spacing after walk %d" % i)
		# The reference must not steer away from its own comparison twin.
		var epoch := assault._spacing_epoch
		if batch:
			assault._spacing_epoch = -1
		var reference_start := Time.get_ticks_usec()
		reference._walk(goal, DT)
		assault._spacing_epoch = epoch
		full_us += Time.get_ticks_usec() - reference_start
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
	if batch and walker._sand_normal != Vector3.ZERO:
		var at := walker.global_transform
		var v := walker.velocity
		var slot := walker._spacing_slot
		# Stale revision, recycled slot and new incarnation must all refuse
		# before writing either the actual body or the shared slot.
		# A second bad request must not be able to claim the slot.
		for bad: int in [0, 1, 2, 2]:
			var result := assault._spacing.walk_body(assault._spacing_points,
				assault._spacing_epoch - int(bad == 0), slot + int(bad == 1), walker, at.origin, goal,
				0., walker._speed, DT, walker._sand_normal, walker.generation + int(bad == 2), walker._sand._clearance)
			_check(result.z.z < 0. and walker.global_transform == at and walker.velocity == v and
				assault._spacing_points[slot] == at.origin, "refuse stale body %d" % bad)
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
