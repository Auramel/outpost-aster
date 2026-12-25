extends SceneTree

# The same script runs on the original and revised director. Only the timed
# block is a cost measurement. The independent solver outside it checks exact
# movement against the old 3x3 cell membership and live actor transforms.
const Kind := AsterBug.Kind
const STEPS := 6
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	_sample(32, 1.24, true)
	_sample(500, 1.24, true)
	_sample(512, 1.24, true)
	_sample(1000, 2.45, false)
	_sample(1500, 1.24, true)
	_sample(1500, 1.24, false)
	print("DENSE SPACING failures=", failures)
	quit(int(failures != 0))

func _sample(count: int, pitch: float, tanks: bool) -> void:
	var assault := AsterAssault.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 723
	var headings := PackedVector3Array()
	var unindexed := PackedVector3Array()
	for i in count:
		var bug := AsterBug.new()
		root.add_child(bug)
		bug.set_physics_process(false)
		bug.kind = Kind.GROUND if i % 4 else Kind.SHOOTER
		if tanks and i % 251 == 2:
			bug.kind = Kind.SUPER_TANK if i == 2 else Kind.TANK
		bug.hp = 0.0 if i % 89 == 17 else 100.0
		bug.state = &"burrowing" if i % 97 == 15 else &"incoming"
		bug.position = Vector3((i % 40 - 20) * pitch + rng.randf_range(-.3, .3), rng.randf_range(-.6, .6),
			300. + floori(i / 40.) * pitch + rng.randf_range(-.3, .3))
		if i % 11 == 10:
			bug.position.y += 8.0
		headings.append(Vector3(rng.randf_range(-.45, .45), 0., -1.).normalized())
		assault.enemies.append(bug)
	# Opposite decisions on the same centre, tank-only reach, and vertical cut.
	assault.enemies[0].position = Vector3(.1, 0, 253.8)
	assault.enemies[1].position = assault.enemies[0].position
	assault.enemies[2].position = Vector3(3.09, 0, 253.8)
	assault.enemies[3].position = Vector3(.1, .7999, 252.9)
	assault.enemies[4].position = Vector3(.1, .8001, 252.9)
	for bug in assault.enemies:
		unindexed.append(bug.position)
	var samples: Array[int] = []
	for trial in 12:
		var start := Time.get_ticks_usec()
		assault._rebuild_grid()
		for tick in STEPS:
			for i in count:
				if assault.enemies[i].state != &"burrowing":
					assault.spacing_velocity(assault.enemies[i], headings[i])
		if trial > 0:
			samples.append(Time.get_ticks_usec() - start)
	samples.sort()
	var cells := {}
	for i in count:
		var bug := assault.enemies[i]
		if bug.state == &"burrowing":
			continue
		var cell := assault._cell(unindexed[i])
		if not cells.has(cell):
			cells[cell] = []
		cells[cell].append(bug)
	var mismatches := 0
	for tick in STEPS:
		# Do not rebuild after moving the bodies. The old grid may still
		# contain a dead or freed actor, or an actor that crossed a cell.
		if tick == 1:
			assault.enemies[3].hp = 0.
			assault.enemies[2].position.x -= 2.2
			var gone := assault.enemies.back() as AsterBug
			assault.enemies.pop_back()
			_release(gone)
		for i in assault.enemies.size():
			var bug := assault.enemies[i]
			if bug.state == &"burrowing":
				continue
			var cell := assault._cell(bug.global_position)
			var reference := []
			for dx in range(-1, 2):
				for dz in range(-1, 2):
					var key := cell + Vector2i(dx, dz)
					if cells.has(key):
						reference.append_array(cells[key])
			var wanted := _reference(bug, headings[i], reference)
			var got := assault.spacing_velocity(bug, headings[i])
			if wanted != got or reference != assault._nearby(cell):
				if mismatches == 0:
					printerr("FAIL spacing n=", count, " tick=", tick, " actor=", i, " expected=", wanted, " got=", got)
				mismatches += 1
			bug.position += headings[i] * .137
	failures += mismatches
	print("DENSE SPACING ", JSON.stringify({"count":count, "tanks":tanks, "pitch":pitch, "mismatches":mismatches,
		"median_grid_plus_six_steps_us":samples[5], "samples_us":samples}))
	for bug in assault.enemies:
		_release(bug)
	assault.free()

func _release(bug: AsterBug) -> void:
	bug._look.free()
	bug._tail.free()
	bug._direct_area.free()
	bug.free()

func _reference(bug: AsterBug, direction: Vector3, others: Array) -> Vector3:
	var at := bug.global_position
	var lateral := Vector3(-direction.z, 0., direction.x)
	var steer := 0.0
	var brake := 0.0
	for other in others:
		if other == bug or not is_instance_valid(other) or other.hp <= 0.:
			continue
		var offset: Vector3 = other.global_position - at
		if absf(offset.y) > .8:
			continue
		offset.y = 0.
		var distance_sq := offset.length_squared()
		var clearance := AsterAssault.TANK_SPACING if bug.is_tank() or other.is_tank() else AsterAssault.SPACING
		if distance_sq >= clearance * clearance:
			continue
		var closeness := 1.0 - sqrt(distance_sq) / clearance
		var across := offset.dot(lateral)
		var ahead := offset.dot(direction)
		var side := signf(across) if absf(across) > .16 else (1.0 if bug.get_instance_id() < other.get_instance_id() else -1.0)
		steer -= side * closeness
		if ahead > 0.:
			brake = maxf(brake, closeness * (1.0 - absf(across) / clearance))
	return direction * (1.0 - brake * .53) + lateral * clampf(steer, -.63, .63)
