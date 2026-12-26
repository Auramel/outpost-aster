extends SceneTree

# The old Vector4 order is the reference including float rounding and ties.
func _initialize() -> void:
	var ranker := AsterTargetOrder.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 723
	var checks := 0
	var errors := 0
	for n in [0,1,32,500,1500]:
		var points := PackedVector3Array()
		var flags := PackedByteArray()
		var priority := PackedFloat32Array()
		for i in n:
			points.append(Vector3(rng.randi_range(-12,12),rng.randi_range(-2,2),rng.randi_range(0,20)))
			flags.append([0,1,2,5][i%4])
			priority.append(float(i%3))
		for required in [1,2,3]:
			for limit in [0.,100.,400.,9999.]:
				var pivot := Vector3(3.,1.,0.)
				var reference: Array[Vector4] = []
				for i in n:
					var d := points[i].distance_squared_to(pivot)
					if (flags[i] & required) != 0 and d <= limit:
						reference.append(Vector4(-priority[i],0,d,i))
				reference.sort()
				var actual := ranker.rank_direct(points,flags,priority,required,pivot,limit)
				checks += 1
				if actual.size() != reference.size():
					errors += 1
					continue
				for i in actual.size():
					errors += int(actual[i] != int(reference[i].w))
	print("ASTER NATIVE ORDER cases=",checks," errors=",errors)
	quit(int(errors > 0))
