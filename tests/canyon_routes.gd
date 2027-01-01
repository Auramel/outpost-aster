extends SceneTree

const Kind = AsterBug.Kind
var failed := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	seed(723)
	var game = load("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.player.alive = false
	var assault: AsterAssault = game.assault
	assault.set_physics_process(false)
	await physics_frame
	await physics_frame
	var pending := {}
	for lane in 5:
		for cave in range(1 if lane == 4 else 12):
			var kind := Kind.SUPER_TANK if lane == 4 else Kind.TANK if lane >= 2 else Kind.GROUND
			var path := assault._ground_route(AsterRedCanyon.heavy_route()) if lane == 4 else assault._cave_route(cave, lane % 2)
			var bug := assault.spawn_enemy(path[0], kind)
			if not bug:
				failed += 1
				continue
			bug.set_entry_path(path.slice(1), 0 if lane == 4 else assault._cave_throat_points(path))
			pending[bug] = Vector3i(cave, lane % 2, kind)
		for frame in 360:
			await physics_frame
	for frame in 60 * 500:
		if pending.is_empty():
			break
		await physics_frame
		if frame % 15 != 0:
			continue
		for bug: AsterBug in pending.keys():
			if bug.state == &"incoming":
				continue
			if bug.global_position.z > 39.0 or bug.hp <= 0.0:
				failed += 1
			print("ARRIVAL ", pending[bug], " ", bug.global_position, " ", frame)
			pending.erase(bug)
			bug.set_physics_process(false)
			bug.set_deferred(&"collision_layer", 0)
			bug.global_position = Vector3(-300, -20, -300)
	for bug: AsterBug in pending:
		printerr("STALL ", pending[bug], " ", bug.global_position, " waypoint ", bug._entry_index, " target ", bug._entry[bug._entry_index])
	print("R6 routes failures=", failed, " stalls=", pending.size())
	var stalls := pending.size()
	pending.clear()
	failed += await preload("res://tests/match_teardown.gd").finish(self, game)
	quit(int(failed > 0 or stalls > 0))
