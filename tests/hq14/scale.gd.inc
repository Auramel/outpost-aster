extends SceneTree

# Read only the metadata block, before any playback or interventions.
func _initialize() -> void:
	for path in OS.get_cmdline_user_args():
		var file := FileAccess.open(path, FileAccess.READ)
		var clip: Dictionary = file.get_var()
		var bodies := {}
		for row in clip.roster:
			var desc: Array = row[3]
			if not desc[1] or desc[0] != &"incoming":
				continue
			var kind: String = AsterBug.Kind.keys()[int(desc[20])]
			var at: Transform3D = row[1]
			var local: Transform3D = desc[7]
			var scale_error := at.basis.get_scale().distance_to(Vector3.ONE)
			var extent := float(desc[10]) * .5 + absf(local.origin.z)
			var limit := .00013 / extent if local.origin.z != 0. else .00025
			if not bodies.has(kind):
				bodies[kind] = [0,0,0,0.,0.]
			var stats: Array = bodies[kind]
			stats[0] += 1
			stats[1] += int(scale_error > limit)
			stats[2] += int(not at.basis.y.is_equal_approx(Vector3.UP))
			stats[3] = maxf(stats[3], scale_error)
			stats[4] = maxf(stats[4], scale_error * extent)
		print("SCALE ",clip.label," ",JSON.stringify(bodies))
	quit()
