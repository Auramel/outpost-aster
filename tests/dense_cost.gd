extends "res://tests/dense_spacing.gd"

# Identical input before/after. Validate every selected source and every
# artillery neighbour count independently of the timed code.
func _run() -> void:
	for count in [32,500,1500]:
		for length in [68.,540.]:
			_measure(count,length)
	print("ASTER DENSE COST failures=",failures)
	quit(int(failures != 0))

func _measure(count: int, length: float) -> void:
	var a := AsterAssault.new()
	var b := AsterBalance.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 71
	var positions := PackedVector3Array()
	for i in count:
		var actor := AsterBug.new()
		root.add_child(actor)
		actor.set_physics_process(false)
		actor._balance = b
		actor.hp = 100.
		actor.position = Vector3(rng.randf_range(-62.,62.),rng.randf_range(0.,6.),32.+rng.randf()*length)
		if i % 83 == 0:
			actor.kind = Kind.STORMCALLER
			actor.veil_radius = 0. if i % 3 == 0 else b.veil_radius
			a._callers.append(actor)
		a.enemies.append(actor)
		positions.append(actor.position)
	positions[0] = Vector3(-5.,0.,75.)
	positions[1] = Vector3(0.,0.,75.)
	positions[2] = Vector3(.001,0.,75.)
	positions[3] = positions[2]
	var grid: Array[int] = []
	var blast: Array[int] = []
	var actual := PackedInt32Array()
	for trial in 14:
		var start := Time.get_ticks_usec()
		a._rebuild_grid()
		var mid := Time.get_ticks_usec()
		actual = AsterAssault.cluster_sizes(positions,25.)
		if trial > 0:
			blast.append(Time.get_ticks_usec() - mid)
			grid.append(mid-start)
	grid.sort()
	blast.sort()
	for i in count:
		var expected := 0
		for point in positions:
			expected += int(positions[i].distance_squared_to(point) < 25.)
		failures += int(expected != actual[i])
		var nearest := INF
		var source: AsterBug
		for caller in a._callers:
			var distance := caller.position.distance_squared_to(a.enemies[i].position)
			if distance < nearest and distance < caller.veil_core_squared():
				source = caller
				nearest = distance
		failures += int(source != a.enemies[i].veil_source)
	print("COST ",count," length=",length," grid_us=",grid[6]," artillery_us=",blast[6])
	for bug in a.enemies:
		_release(bug)
	a.free()
