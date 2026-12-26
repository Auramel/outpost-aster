extends "res://tests/hq9_lifetime.gd"

# Exercise the real spacing buffer in the same three teardown cycles as HQ-9.
# The scene and its solver are held weakly across cycles.
var solver_ref: WeakRef
var trial_ref: WeakRef

func _snapshot(tag: String) -> Array:
	var result := super._snapshot(tag)
	if tag.begins_with("live"):
		var director: Node = current_scene.assault
		solver_ref = weakref(director._spacing)
		for node in current_scene.get_children():
			if node is AsterBug:
				director.enemies.append(node)
		director._rebuild_grid()
		if director._spacing_points.size() != 1500:
			failed += 1
		if "--hq10-fast" in OS.get_cmdline_user_args():
			trial_ref = weakref(director._hq10)
			director._hq10.prepare(0., 1. / 60.)
			var count: Dictionary = director._spacing.counters()
			print("HQ10 MEMORY ", tag, " index=", count.index_bytes, " steps=", count.step_buffer_bytes)
			if not director._hq10.valid or count.index_bytes <= 0 or count.step_buffer_bytes <= 0:
				failed += 1
		else:
			director._spacing.prepare_walks(director._spacing_points, director._spacing_epoch)
		director.enemies.clear()
		director._rebuild_grid()
	elif tag.begins_with("exit"):
		if solver_ref.get_ref() != null or (trial_ref != null and trial_ref.get_ref() != null):
			failed += 1
		if result != [0, 0, 0]:
			failed += 1
	return result
