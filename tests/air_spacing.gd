extends SceneTree

var failed := false

func _initialize() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 723
	for n in [12, 40, 100, 500]:
		var positions := PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3(2.6, 0, 0), Vector3(-2.5999, 0, 0)])
		while positions.size() < n:
			positions.append(Vector3(rng.randf_range(-32,32),rng.randf_range(-1,3),rng.randf_range(-12,12)))
		_run(positions)
	quit(int(failed))

func _run(points: PackedVector3Array) -> void:
	var a := AsterAssault.new()
	for p in points:
		a._airborne.append(AsterFlyingBug.new())
	var reference := PackedVector3Array()
	var times := [[], []]
	for trial in 13:
		for actor in a._airborne:
			actor.air_drift = Vector3.ZERO
		var mark := Time.get_ticks_usec()
		_reference(a._airborne, points)
		times[0].append(Time.get_ticks_usec() - mark)
		reference.clear()
		for actor in a._airborne:
			reference.append(actor.air_drift)
			actor.air_drift = Vector3.ZERO
		mark = Time.get_ticks_usec()
		a._separate_aircraft(points)
		times[1].append(Time.get_ticks_usec() - mark)
		for index in points.size():
			if a._airborne[index].air_drift != reference[index]:
				if not failed:
					printerr("FAIL at ", index, ": ", a._airborne[index].air_drift, " vs ", reference[index])
				failed = true
	for samples in times:
		samples.sort()
	print("AIR n=", points.size(), " brute_us=", times[0][6], " grid_us=", times[1][6], " mismatch=", failed)
	for actor in a._airborne:
		actor._look.free()
		actor._tail.free()
		actor._direct_area.free()
		actor.free()
	a.free()

func _reference(_airborne: Array[AsterFlyingBug], flight_positions: PackedVector3Array) -> void:
	const AIR_SPACING := AsterAssault.AIR_SPACING
	for index in range(_airborne.size()):
		var first := _airborne[index]
		var at := flight_positions[index]
		for neighbor in range(index + 1, _airborne.size()):
			var distance_sq := at.distance_squared_to(flight_positions[neighbor])
			if distance_sq >= AIR_SPACING * AIR_SPACING:
				continue
			var distance := sqrt(distance_sq)
			var offset := flight_positions[neighbor] - at
			var away := -offset / distance if distance > 0.01 else Vector3.RIGHT
			var separation := away * (2.7 * (1.0 - distance / AIR_SPACING))
			first.air_drift += separation
			var second := _airborne[neighbor]
			second.air_drift -= separation
