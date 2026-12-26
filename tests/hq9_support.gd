extends "res://tests/canyon_sand_step.gd"

# Shadow calculation only. The real body always takes the ordinary Jolt sweep.
# For a .52 radius capsule at .58, the lower sphere centre is .535 above the feet.
func _run() -> void:
	seed(723)
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	assault = game.assault
	game.set_physics_process(false)
	assault.set_physics_process(false)
	game.player.alive = false
	await physics_frame
	var walker := _spawn(0., 36., Kind.GROUND)
	var query := KinematicCollision3D.new()
	var count := 0
	var different := 0
	var over := 0
	var max_error := 0.
	var first := -1
	var points := PackedVector3Array()
	var normal := PackedVector3Array()
	var micros := 0
	for z in [26., 33., 46., 64., 113., 211., 253., 317., 450., 545.]:
		for i in 1024:
			var x := randf_range(-48.,48.)
			var depth: float = z + randf_range(0., 6.)
			var at := Vector3(x, AsterRedCanyon.height(x, depth), depth)
			var start := Time.get_ticks_usec()
			var found := walker.test_move(Transform3D(Basis.IDENTITY,at + Vector3.UP*.12),Vector3.DOWN*.24,query,walker.safe_margin)
			micros += Time.get_ticks_usec() - start
			if not found or query.get_normal().y < .85 or not walker._sand._sand.has(query.get_collider_rid()):
				continue
			points.append(at + Vector3.UP*.12 + query.get_travel())
			normal.append(query.get_normal())
	var begin := Time.get_ticks_usec()
	for i in points.size():
		var p := points[i]
		var h := AsterRedCanyon.height(p.x,p.z)
		var dx := (AsterRedCanyon.height(p.x+.04,p.z) - AsterRedCanyon.height(p.x-.04,p.z)) / .08
		var dz := (AsterRedCanyon.height(p.x,p.z+.04) - AsterRedCanyon.height(p.x,p.z-.04)) / .08
		var n := Vector3(-dx,1.,-dz).normalized()
		var y := h + (.52 + walker.safe_margin) / n.y - .535
		var error := absf(y - p.y)
		if error > 0. or n != normal[i]:
			different += 1
			if first < 0:
				first = i
		if error >= .004:
			over += 1
		max_error = maxf(error, max_error)
		count += 1
	print("ASTER SUPPORT samples=",count," different=",different," first=",first," over4mm=",over," max_m=",max_error,
		" sweep_us=",micros," estimate_us=",Time.get_ticks_usec()-begin)
	current_scene = null
	game.queue_free()
	for i in 6:
		await process_frame
	quit()
