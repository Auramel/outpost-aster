extends SceneTree

# Fixed-step CPU diagnostic only. This never contributes to a rendered FPS window.
# The director and defence timers are stopped. The actors still move through Jolt.
const GAME := preload("res://scenes/outpost.tscn")
const DELTA := 1.0 / 60.0
const SAMPLES := 18
const BLOCKS := 11
const GROUND := 80
const FLYERS := 40
var game: Node
var assault: AsterAssault
var ground: Array[AsterBug] = []
var flyers: Array[AsterBug] = []
var sockets: Array[Node3D] = []
var scan := AsterTurret.TargetScan.new()

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-march-cost-%d.cfg" % OS.get_process_id())
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	game = GAME.instantiate()
	game.balance = game.balance.duplicate()
	game.balance.initial_turrets = PackedInt32Array([10, 3, 4, 4])
	root.add_child(game)
	assault = game.assault
	game.set_physics_process(false)
	assault.set_physics_process(false)
	await physics_frame
	await physics_frame
	var caves := PackedInt64Array()
	for step in AsterRedCanyon.ground_size():
		var start := Time.get_ticks_usec()
		assault._prepare_cave(game.get_world_3d())
		caves.append(Time.get_ticks_usec() - start)
		await physics_frame
	print("ASTER MARCH CAVES ",JSON.stringify({"us":caves, "routes":assault._cave_routes.size(),
		"branches":hash(assault._cave_branches)}))
	seed(723)
	for index in GROUND + FLYERS:
		var air := index >= GROUND
		var bug := assault.spawn_enemy(Vector3(0, 10, 90), AsterBug.Kind.FLYER if air else AsterBug.Kind.GROUND)
		bug.set_physics_process(false)
		bug._phase = float((723 + index * 17) % 37)
		bug._stride_phase = fmod(bug._phase * .27, 1.0)
		if air:
			flyers.append(bug)
		else:
			ground.append(bug)
		for organ in bug._organs:
			sockets.append_array(organ.hitboxes)
		for mesh: MeshInstance3D in bug.find_children("*","MeshInstance3D",true,false):
			sockets.append(mesh)
	if ground.size() != GROUND or flyers.size() != FLYERS or game.turrets.size() != 21 or assault._cave_routes.size() != 12:
		printerr("FAIL march roster")
		game.free()
		quit(1)
		return
	await _sample(false)
	await _sample(true)
	game.free()
	quit()

func _sample(dense: bool) -> void:
	for index in GROUND:
		var bug := ground[index]
		var spacing := 1.2 if dense else 6.0
		var x := (index % 10 - 4.5) * spacing
		var z := (33.0 if dense else 245.0) + floori(index / 10.0) * spacing
		bug.global_position = Vector3(x, AsterTerrain.surface_height(x,z) + .06, z)
		bug.velocity = Vector3.ZERO
		bug.set_entry_path(PackedVector3Array([Vector3(x,0,z - 28.0)]))
	for index in FLYERS:
		var bug := flyers[index] as AsterFlyingBug
		var x := (index % 8 - 3.5) * 2.6
		var z := (46.0 if dense else 263.0) + floori(index / 8.0) * 2.6
		bug.global_position = Vector3(x, AsterTerrain.surface_height(x,z) + 10.0, z)
		bug.velocity = Vector3.ZERO
		bug._turn_side = 1.0
	await physics_frame
	var costs := {"grid":[], "ground":[], "flyers":[], "steer":[], "pose":[], "notify":[], "scan":[], "rest":[], "tick":[]}
	var target_count := 0
	var chosen := PackedInt32Array()
	var check_targets := "--targets" in OS.get_cmdline_user_args()
	var movement := PackedInt64Array()
	for block in range(BLOCKS+1):
		var totals := {}
		for key in costs:
			totals[key] = 0
		for step in SAMPLES:
			var start := Time.get_ticks_usec()
			if step % 6 == 0:
				assault._rebuild_grid()
			var gridded := Time.get_ticks_usec()
			for bug in ground:
				bug._move(DELTA)
			var moved := Time.get_ticks_usec()
			for bug in flyers:
				bug._move(DELTA)
			var moved_air := Time.get_ticks_usec()
			# Additional independent pass over the current neighborhood cache.
			for bug in ground:
				assault.spacing_velocity(bug,Vector3.FORWARD)
			var steered := Time.get_ticks_usec()
			for bug in assault.enemies:
				bug._update_pose(DELTA)
			var posed := Time.get_ticks_usec()
			# Forced notification is a proxy, not the renderer's normal batch.
			for socket in sockets:
				socket.force_update_transform()
			var synced := Time.get_ticks_usec()
			scan.prepared = false
			for mount: AsterTurret in game.turrets:
				var target := mount._find_enemy(assault.enemies,mount._head.global_position,scan)
				if check_targets:
					chosen.append(assault.enemies.find(target))
				if target != null:
					target_count += 1
			var scanned := Time.get_ticks_usec()
			await physics_frame
			var finish := Time.get_ticks_usec()
			totals.grid += gridded - start
			totals.ground += moved - gridded
			totals.flyers += moved_air - moved
			totals.steer += steered - moved_air
			totals.pose += posed - steered
			totals.notify += synced - posed
			totals.scan += scanned - synced
			totals.rest += finish - scanned
			totals.tick += finish - start
		if block > 0:
			for key in costs:
				costs[key].append(float(totals[key]) / SAMPLES)
		for bug in assault.enemies:
			movement.append(hash([bug.global_transform,bug.velocity,bug.state,bug._entry_index,bug._detour_index]))
	var medians := {}
	for key in costs:
		var sorted: Array = costs[key].duplicate()
		sorted.sort()
		medians[key] = sorted[BLOCKS >> 1]
	print("ASTER MARCH COST ",JSON.stringify({"dense":dense, "bodies":assault.enemies.size(), "nodes":sockets.size(),
		"steps_per_block":SAMPLES, "median_us":medians, "blocks_us":costs,
		"hash":hash(movement), "acquisitions":target_count, "choices":chosen.size(), "target_hash":hash(chosen)}))
