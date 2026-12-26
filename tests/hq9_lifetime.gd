extends SceneTree
# Diagnostic only. Do not change production quotas or Jolt limits.
const MATCH := preload("res://scenes/outpost.tscn")
var failed := 0

func _initialize() -> void:
	_run.call_deferred()

func _snapshot(tag: String) -> Array:
	var bodies := root.find_children("*", "PhysicsBody3D", true, false).size()
	var areas := root.find_children("*", "Area3D", true, false).size()
	var shapes := root.find_children("*", "CollisionShape3D", true, false).size()
	print("HQ9 OBJECTS ",tag," bodies=",bodies," areas=",areas," shapes=",shapes,
		" nodes=",get_node_count()," orphan=",Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
		" objects=",Performance.get_monitor(Performance.OBJECT_COUNT)," bytes=",OS.get_static_memory_usage())
	return [bodies,areas,shapes]

func _run() -> void:
	if "--automated" not in OS.get_cmdline_user_args() or DisplayServer.get_name() != "headless":
		quit(2)
		return
	for p in ProjectSettings.get_property_list():
		if "max_bodies" in p.name:
			print("HQ9 LIMIT ", p.name, " ", ProjectSettings.get_setting(p.name))
	for cycle in 3:
		await _cycle(cycle)
		for frame in 20:
			await process_frame
		_snapshot("exit%d" % cycle)
	print("ASTER LIFETIME failures=",failed)
	quit(int(failed > 0))

func _cycle(cycle: int) -> void:
	var game := MATCH.instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	await physics_frame
	var baseline := _snapshot("base%d" % cycle)
	var actors: Array[AsterBug] = []
	for i in 1500:
		var actor := AsterAssault.make_bug(AsterBug.Kind.GROUND)
		game.add_child(actor)
		actor.global_position = Vector3((i % 50 - 25) * 1.65, 12, 45 + floori(i / 50.) * 1.65)
		actor.setup(game,AsterBug.Kind.GROUND,Vector2.ZERO)
		actor.set_physics_process(false)
		actors.append(actor)
	var alive := _snapshot("live%d" % cycle)
	if alive[0] - baseline[0] != 1500 or alive[1] - baseline[1] != 1500:
		failed += 1
	for bug in actors:
		bug.damage(100000.,Vector3.INF,Vector3.UP,INF,-1,true)
	await physics_frame
	_snapshot("fall%d" % cycle)
	for tick in 105:
		await physics_frame
	for i in actors.size():
		if is_instance_valid(actors[i]):
			failed += 1
	actors.clear()
	_snapshot("freed%d" % cycle)
	current_scene = null
	game.queue_free()
