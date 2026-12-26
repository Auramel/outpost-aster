extends "res://tests/dense_spacing.gd"

# --headless --fixed-fps 60 --script res://tests/native_spacing.gd -- --automated
# Run dense_spacing.gd unchanged on A and B for the end-to-end comparison.
# Here the profiler is enabled only on a second, isolated kernel. No rendering,
# collisions, animation or combat are included in the timing breakdown.
func _run() -> void:
	await physics_frame
	_lifetime()
	_walk_plans()
	for n in [32, 500, 1500]:
		_cost(n)
	print("ASTER NATIVE PARITY failures=", failures)
	quit(int(failures != 0))

func _check(condition: bool, label: String) -> void:
	if not condition:
		if failures < 12:
			printerr("FAIL native spacing ", label)
		failures += 1

func _actor(a: AsterAssault, at: Vector3, heavy := false) -> AsterBug:
	var bug := AsterBug.new()
	root.add_child(bug)
	bug.set_physics_process(false)
	bug.position = at
	bug.hp = 100.
	bug.kind = Kind.TANK if heavy else Kind.GROUND
	bug.collision_layer = 0
	bug.collision_mask = 0
	a.enemies.append(bug)
	return bug

func _walk_plans() -> void:
	var a := AsterAssault.new()
	var at := Vector3(3.2, 0., 40.)
	var walker := _actor(a, at)
	var other := _actor(a, at + Vector3(.3, 0., -.8))
	a._rebuild_grid()
	var solver := a._spacing
	var points := a._spacing_points
	var epoch := a._spacing_epoch
	var id := walker.get_instance_id()
	var goal := at + Vector3.FORWARD * 5.
	solver.walk(points, epoch, 0, id, at, goal, 0.)
	solver.prepare_walks(points, epoch)
	other.global_position += Vector3.LEFT * .7
	var plan := solver.walk(points, epoch, 0, id, at, goal, 0.)
	_check(plan.y == _reference(walker, Vector3.FORWARD, [other]), "live neighbour after preparation")
	_check(solver.counters().reused == 1, "plan consumed once")
	for offset in [Vector3.ZERO, Vector3(.001,0.,-.48), Vector3(.33,0.,-1.1), Vector3(.08,0.,-1.85)]:
		solver.prepare_walks(points, epoch)
		walker.global_position += Vector3(.01, 0., .02)
		at = walker.global_position
		var point: Vector3 = at + offset
		plan = solver.walk(points, epoch, 0, id, at, point, 0.)
		var vector := point - at
		var direction := vector.normalized()
		var expected := direction.lerp(_reference(walker, direction, [other]), smoothstep(.48, 1.85, vector.length()))
		_check(plan.x == direction and plan.y == expected and plan.z.y == vector.length(), "replan after push and new goal")
	var queries: int = solver.counters().queries
	solver.walk(points, epoch, 0, id, at, at + Vector3.RIGHT, 1.1)
	_check(solver.counters().queries == queries, "arrival precedes steering")
	a._rebuild_grid()
	plan = solver.walk(points, epoch, 0, id, at, at + Vector3.FORWARD * 5., 0.)
	_check(plan.y == Vector3.FORWARD and solver.counters().stale == 1, "retired plan cannot steer")
	_release(other)
	_release(walker)
	a.free()

func _lifetime() -> void:
	var a := AsterAssault.new()
	var forward := Vector3.FORWARD
	_check(a._spacing.get_class() == &"AsterGroundSpacing", "extension not registered")
	a._rebuild_grid()
	_check(a._nearby(Vector2i.ZERO).is_empty(), "empty bucket")
	var at := Vector3(-3.9, 0., 62.1)
	var self_actor := _actor(a, at)
	var other := _actor(a, at + Vector3(2.99, 0, 0), true)
	other._build_hitbox()
	a._rebuild_grid()
	for delta in [Vector3(2.99, 0, 0), Vector3(3., 0, 0), Vector3(.15999, .7999, -.66),
			Vector3(.16001, .8001, -.66), Vector3.ZERO, Vector3(.16001, 0, -.66)]:
		other.global_position = at + delta
		_check(a.spacing_velocity(self_actor, forward) == _reference(self_actor, forward, [other]), "live position / tie")
	other.move_and_collide(Vector3(.5, 0, 0))
	_check(a._spacing_points[1] == other.global_position, "push visible before next actor")
	other.hp = 0.
	_check(a.spacing_velocity(self_actor, forward) == forward, "dead actor")
	other.hp = 1.
	_check(a.spacing_velocity(self_actor, forward) == _reference(self_actor, forward, [other]), "same lifetime")
	other.generation += 1
	_check(a.spacing_velocity(self_actor, forward) == forward, "reused actor before new membership")
	a._rebuild_grid()
	_check(a.spacing_velocity(self_actor, forward) == _reference(self_actor, forward, [other]), "new lifetime")
	var old := a._spacing_epoch
	var previous := a._spacing_points
	a.enemies.erase(other)
	var replacement := _actor(a, at + Vector3(0, 0, -.76))
	a._rebuild_grid()
	other.global_position = at
	_check(a._spacing_points[1] == replacement.global_position, "retired body wrote into recycled slot")
	_check(a._spacing.steer(previous, old, self_actor.get_instance_id(), false, at, forward) == forward,
		"stale revision accepted")
	_check(a._spacing.counters().stale == 1, "stale counter")
	_release(other)
	a.enemies.erase(replacement)
	_release(replacement)
	_check(a.spacing_velocity(self_actor, forward) == forward, "freed actor")
	var newcomer := _actor(a, at)
	a._rebuild_grid()
	_check(a.spacing_velocity(newcomer, forward) == _reference(newcomer, forward, [self_actor]), "new actor")
	newcomer.state = &"burrowing"
	a._rebuild_grid()
	_check(a.spacing_velocity(self_actor, forward) == forward, "burrowing actor")
	a.free()
	var fresh := AsterAssault.new()
	_check(fresh._spacing.counters().queries == 0 and fresh._spacing.counters().grids == 0, "restart")
	_check(fresh.spacing_velocity(self_actor, forward) == forward, "previous match leaked")
	_release(newcomer)
	_release(self_actor)
	fresh.free()

# Test-only packed GDScript control. Same X/Z ranges and insertion order,
# live packed inputs, no calls to the native implementation or scene nodes.
class PackedControl:
	var cells := {}
	var points: PackedVector3Array
	var ids: PackedInt64Array
	var tanks: PackedByteArray

	func load_inputs(p: PackedVector3Array, actors: PackedInt64Array, heavy: PackedByteArray) -> void:
		points = p
		ids = actors
		tanks = heavy
		cells.clear()
		for i in points.size():
			var key := _cell(points[i])
			if not cells.has(key):
				cells[key] = []
			cells[key].append(i)

	func _cell(at: Vector3) -> Vector2i:
		return Vector2i(floori(at.x / AsterAssault.CELL_SIZE), floori(at.z / AsterAssault.CELL_SIZE))

	func steer(i: int, heading: Vector3) -> Vector3:
		var at := points[i]
		var cell := _cell(at)
		var lateral := Vector3(-heading.z, 0., heading.x)
		var turn := 0.
		var brake := 0.
		for tile in AsterAssault.NEIGHBORS:
			var occupants: Variant = cells.get(cell + tile)
			if occupants == null:
				continue
			for j: int in occupants:
				if j == i:
					continue
				var offset := points[j] - at
				if absf(offset.y) > .8:
					continue
				offset.y = 0.
				var clearance := AsterAssault.TANK_SPACING if tanks[i] or tanks[j] else AsterAssault.SPACING
				var ds := offset.length_squared()
				if ds >= clearance * clearance:
					continue
				var closeness := 1. - sqrt(ds) / clearance
				var across := offset.dot(lateral)
				var side := signf(across) if absf(across) > .16 else (1. if ids[i] < ids[j] else -1.)
				turn -= side * closeness
				if offset.dot(heading) > 0.:
					brake = maxf(brake, closeness * (1. - absf(across) / clearance))
		return heading * (1. - brake * .53) + lateral * clampf(turn, -.63, .63)

func _cost(count: int) -> void:
	var a := AsterAssault.new()
	var native := AsterGroundSpacing.new()
	var control := PackedControl.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 723
	var directions := PackedVector3Array()
	var actual := PackedVector3Array()
	var expected := PackedVector3Array()
	var packed := PackedVector3Array()
	var points := PackedVector3Array()
	var ids := PackedInt64Array()
	var tanks := PackedByteArray()
	for i in count:
		var at := Vector3((i % 40 - 20) * 1.24 + rng.randf_range(-.3, .3), rng.randf_range(-.6, .6),
			300. + floori(i / 40.) * 1.24 + rng.randf_range(-.3, .3))
		_actor(a, at, i % 41 == 0)
		directions.append(Vector3(rng.randf_range(-.45, .45), 0., -1.).normalized())
	actual.resize(count)
	packed.resize(count)
	ids.resize(count)
	tanks.resize(count)
	var original_cells := {}
	for bug in a.enemies:
		var key := a._cell(bug.position)
		if not original_cells.has(key):
			original_cells[key] = []
		original_cells[key].append(bug)
	for i in count:
		var nearby := []
		var cell := a._cell(a.enemies[i].position)
		for tile in AsterAssault.NEIGHBORS:
			if original_cells.has(cell + tile):
				nearby.append_array(original_cells[cell + tile])
		expected.append(_reference(a.enemies[i], directions[i], nearby))
	var timings := {"collect":[], "copy":[], "grid":[], "solve":[], "bridge_and_loop":[], "apply":[],
		"native_total":[], "packed_gd_grid":[], "packed_gd_solve":[]}
	var counters := {}
	for trial in 10:
		native.reset_counters(true)
		var start := Time.get_ticks_usec()
		points = PackedVector3Array()
		points.resize(count)
		for i in count:
			var actor := a.enemies[i]
			points[i] = actor.global_position
			ids[i] = actor.get_instance_id()
			tanks[i] = int(actor.is_tank())
			actor._track_spacing(points, i)
		var collected := Time.get_ticks_usec()
		var epoch := native.rebuild(points, ids, tanks, AsterAssault.CELL_SIZE, AsterAssault.SPACING, AsterAssault.TANK_SPACING)
		for i in count:
			actual[i] = native.steer(points, epoch, ids[i], tanks[i] != 0, points[i], directions[i])
		var solved := Time.get_ticks_usec()
		for i in count:
			a.enemies[i].velocity = directions[i].lerp(actual[i], .85) * 4.
		var finish := Time.get_ticks_usec()
		counters = native.counters()
		var gd_start := Time.get_ticks_usec()
		control.load_inputs(points, ids, tanks)
		var gd_grid := Time.get_ticks_usec()
		for i in count:
			packed[i] = control.steer(i, directions[i])
		var gd_done := Time.get_ticks_usec()
		_check(actual == expected and packed == expected, "different output at n=%d trial=%d" % [count, trial])
		if trial == 0:
			continue
		var copy_us := float(counters.copy_ns) * .001
		var grid_us := float(counters.grid_ns) * .001
		var solve_us := float(counters.solve_ns) * .001
		timings.collect.append(collected-start)
		timings.copy.append(copy_us)
		timings.grid.append(grid_us)
		timings.solve.append(solve_us)
		timings.bridge_and_loop.append(solved-collected-copy_us-grid_us-solve_us)
		timings.apply.append(finish-solved)
		timings.native_total.append(finish-start)
		timings.packed_gd_grid.append(gd_grid-gd_start)
		timings.packed_gd_solve.append(gd_done-gd_grid)
	_check(counters.queries == count and counters.accepted > 0 and counters.stale == 0, "native counters")
	var median := {}
	for label in timings:
		timings[label].sort()
		median[label] = timings[label][4]
	print("ASTER SPACING COST ", JSON.stringify({"count":count, "median_us":median, "counters":counters,
		"rebuilds":1, "steps":1, "samples_us":timings}))
	for actor in a.enemies:
		_release(actor)
	a.free()
