extends SceneTree

# The director already prepares each distinct cave branch once. Compare the
# remaining per-spawn handoff with a shared immutable suffix and throat count.
# Indexed is an optimistic bound: the branch ID is assumed to be available.
const GAME := preload("res://scenes/outpost.tscn")
const SAMPLES := 15
const PASSES := 64
var assault: AsterAssault
var walker: AsterBug
var paths: Array[PackedVector3Array] = []
var by_path: Dictionary[PackedVector3Array, Array] = {}
var entries: Array[PackedVector3Array] = []
var throats := PackedInt32Array()

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-march-routes-%d.cfg" % OS.get_process_id())
	var game := GAME.instantiate()
	root.add_child(game)
	assault = game.assault
	game.set_physics_process(false)
	assault.set_physics_process(false)
	await physics_frame
	await physics_frame
	assault._rng.seed = 723
	assault._scatter(1)
	for cave in assault._cave_routes.size():
		paths.append_array(assault._cave_branches[cave])
	if assault._cave_routes.size() != 12 or paths.is_empty():
		printerr("FAIL march branch roster")
		game.free()
		quit(1)
		return
	walker = assault.spawn_enemy(Vector3(0,1,39))
	walker.set_physics_process(false)
	var bytes := 0
	var build_us := Time.get_ticks_usec()
	for path in paths:
		entries.append(path.slice(1))
		throats.append(assault._cave_throat_points(path))
	build_us = Time.get_ticks_usec() - build_us
	var lookup_us := Time.get_ticks_usec()
	for index in paths.size():
		by_path[paths[index]] = [entries[index],throats[index]]
	lookup_us = Time.get_ticks_usec() - lookup_us
	for index in paths.size():
		var route := paths[index]
		walker.set_entry_path(route.slice(1),assault._cave_throat_points(route))
		var entry := by_path[route]
		if walker._entry != entry[0] or walker._entry != entries[index] or walker._confined_entry_points != entry[1] \
				or walker._confined_entry_points != throats[index] or walker._entry_index != 0:
			printerr("FAIL march branch ",index)
			game.free()
			quit(1)
			return
		bytes += entries[index].to_byte_array().size()
	var costs := {"slice":[], "lookup":[], "indexed":[]}
	var order := ["slice","lookup","indexed"]
	for block in SAMPLES+1:
		for mode: String in order:
			var start := Time.get_ticks_usec()
			match mode:
				"slice":
					for repeat in PASSES:
						for path in paths:
							walker.set_entry_path(path.slice(1),assault._cave_throat_points(path))
				"lookup":
					for repeat in PASSES:
						for path in paths:
							var entry := by_path[path]
							walker.set_entry_path(entry[0],entry[1])
				"indexed":
					for repeat in PASSES:
						for index in paths.size():
							walker.set_entry_path(entries[index],throats[index])
			var elapsed := Time.get_ticks_usec() - start
			if block > 0:
				costs[mode].append(float(elapsed) / (PASSES * paths.size()))
		order.push_back(order.pop_front())
	var medians := {}
	for mode in order:
		var times: Array = costs[mode].duplicate()
		times.sort()
		medians[mode] = times[SAMPLES >> 1]
	print("ASTER MARCH ROUTES ",JSON.stringify({"paths":paths.size(), "branches":hash(assault._cave_branches),
		"suffix_bytes":bytes, "build_us":build_us, "lookup_extra_us":lookup_us,
		"passes_per_block":PASSES, "median_us_per_spawn":medians, "blocks_us_per_spawn":costs}))
	var errors := await preload("res://tests/match_teardown.gd").finish(self, game)
	quit(int(errors > 0))
