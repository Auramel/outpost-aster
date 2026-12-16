extends SceneTree

# Script-only pose cost. The director, rendering, collision flush and transform
# readback are outside the timed blocks. See performance_contract.gd for hashes.
const GAME := preload("res://scenes/outpost.tscn")
const MIX := [40, 24, 6, 6, 8, 8, 7, 20, 1]
const TICKS := 120
const BLOCKS := 15

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-stage2-cost-%d.cfg" % OS.get_process_id())
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	var game := GAME.instantiate()
	root.add_child(game)
	game.process_mode = Node.PROCESS_MODE_DISABLED
	seed(723)
	var actors: Array[AsterBug] = []
	for kind in AsterBug.Kind.size():
		var bug: AsterBug = game.assault.spawn_enemy(Vector3(kind-4,2,43),kind)
		bug._phase = float(kind*3)
		bug._stride_phase = .43
		bug._stride_weight = .63
		if bug is AsterFlyingBug:
			bug._turn_side = 1.0
		actors.append(bug)
	var poses := []
	for bug in actors:
		poses.append(_pose_hash(bug))
	print("POSE ",poses," HASH ",hash(poses))
	var args := OS.get_cmdline_user_args()
	var expected := args.find("--pose-hash")
	if expected >= 0 and (expected+1 >= args.size() or str(hash(poses)) != args[expected+1]):
		printerr("FAIL pose hash")
		game.free()
		quit(1)
		return

	for bug in actors:
		var single: Array[AsterBug] = [bug]
		_measure(AsterFaunaModels.FAMILIES[bug.kind],single)
	# Top up the same nine actors to the exact render_probe.gd mixed roster.
	for kind in MIX.size():
		for index in range(1, MIX[kind]):
			var bug: AsterBug = game.assault.spawn_enemy(Vector3(index%16-8,2,43+kind),kind)
			actors.append(bug)
	if actors.size() != 120 or game.assault.enemies.size() != 120 or game.assault.flyer_count != 40:
		printerr("FAIL mixed roster")
		game.free()
		quit(1)
		return
	for index in actors.size():
		var bug := actors[index]
		bug._phase = float((723+index*17)%37)
		bug._stride_phase = fmod(bug._phase*.27,1.0)
		bug._stride_weight = .63
	_measure("mixed",actors)
	if "--shells" in args and not _shells(actors):
		printerr("FAIL near shell")
		game.free()
		quit(1)
		return
	game.free()
	quit()

func _shells(actors: Array[AsterBug]) -> bool:
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.make_current()
	var count := 0
	for bug in actors:
		for distance: float in [10.0, .1, 6.5, 8.0, 6.5]:
			camera.global_position = bug.global_position + Vector3.BACK*distance
			bug.call("_process",0.0)
			var near_eye := distance < 1.0 or (distance == 6.5 and count % 5 == 2)
			var parts: Array = bug.get("_shell_parts")
			if parts.is_empty():
				return false
			for part: MeshInstance3D in parts:
				var active := part.get_active_material(0) as StandardMaterial3D
				if active.cull_mode != (BaseMaterial3D.CULL_DISABLED if near_eye else BaseMaterial3D.CULL_BACK):
					return false
				if part.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
					return false
			count += 1
	camera.free()
	print("ASTER SHELLS ",count," positions")
	return count == actors.size()*5

func _pose_hash(bug: AsterBug) -> int:
	var solids := bug.find_children("*","MeshInstance3D",true,false)
	var organs := bug.find_children("*","Area3D",true,false)
	var pose := []
	for tick in TICKS:
		bug.velocity = Vector3(sin(tick*.1),0,1.5)
		bug._strike_left = .19 if tick % 23 < 10 else .0
		bug._flash = .09 if tick % 29 == 0 else .0
		bug._update_pose(1./60)
		var values := []
		for part: Node3D in solids:
			values.append(part.global_transform)
		for area: Area3D in organs:
			values.append(area.global_transform)
		pose.append(hash(values))
	return hash(pose)

func _measure(label: String, actors: Array[AsterBug]) -> void:
	var samples := PackedInt64Array()
	for block in range(BLOCKS+1):
		for bug in actors:
			bug.velocity = Vector3(sin(block*.1),0,1.5)
			bug._strike_left = .19 if block%2 else .0
			bug._flash = .09 if block%3 == 0 else .0
			bug._stride_weight = .63
		var start := Time.get_ticks_usec()
		for tick in TICKS:
			for bug in actors:
				bug._update_pose(1./60)
		var duration := Time.get_ticks_usec()-start
		if block > 0:
			samples.append(duration)
	var sorted := samples.duplicate()
	sorted.sort()
	var median := float(sorted[BLOCKS >> 1])/TICKS
	print("ASTER POSE COST ",JSON.stringify({"kind":label, "actors":actors.size(), "ticks_per_block":TICKS,
		"block_us":samples, "median_us_per_tick":median, "median_us_per_actor":median/actors.size()}))
