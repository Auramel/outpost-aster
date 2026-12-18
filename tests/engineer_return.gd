extends SceneTree

# --fixed-fps 60 --script tests/engineer_return.gd -- --automated [--stress]
const GAME := preload("res://scenes/outpost.tscn")
const DT := 1.0 / 60.0

var game: Node
var service: AsterEngineering
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	seed(123)
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-engineers-%s.cfg" % OS.get_process_id())
	game = GAME.instantiate()
	game.balance = game.balance.duplicate()
	game.balance.engineer_initial_count = 5
	game.balance.initial_turrets = PackedInt32Array([10, 4, 4, 4])
	root.add_child(game)
	game.set_physics_process(false)
	game.player.set_physics_process(false)
	game.assault.set_physics_process(false)
	service = game.engineering
	await physics_frame
	await physics_frame
	_check(service.robots.size() == 5 and _at_home(), "five engineers start in their own slots")
	await _consecutive_jobs()
	if failures == 0:
		await _breach()
		await _blocked_job()
	if failures == 0 and "--stress" in OS.get_cmdline_user_args():
		await _mass_rebuild()
	print("ASTER ENGINEER RETURN checks=", checks, " failures=", failures)
	game.queue_free()
	await process_frame
	await process_frame
	OS.delay_msec(100)
	quit(int(failures > 0))

func _consecutive_jobs() -> void:
	var outer: AsterStructure = game.get_node("Outwork02")
	var inner: AsterStructure = game.get_node("MainWall02")
	outer.damage(80.0, INF)
	await _until(func() -> bool: return outer.hp == outer.max_hp, "repair outer wall")
	# Dispatch again while all five are still over the previous job.
	inner.damage(50.0, INF)
	await _until(func() -> bool: return inner.hp == inner.max_hp, "pick up the next repair on the high deck")
	await _until(_at_home, "return after two consecutive repairs")

func _breach() -> void:
	var wall: AsterStructure = game.get_node("MainWall01")
	var turret: AsterTurret = wall.mounted_turrets.front()
	wall.damage(wall.max_hp, INF)
	_check(not wall.blocking and turret.rebuilding, "breach brings down the mounted gun")
	await _until(func() -> bool: return wall.blocking and wall.hp == wall.max_hp and turret.hp == turret.max_hp,
		"restore the wall and mounted gun")
	await _until(_at_home, "clear the west gallery and park after rebuilding")

func _blocked_job() -> void:
	var gate: AsterStructure = game.get_node("InnerGate")
	var wall: AsterStructure = game.get_node("MainWall07")
	gate.damage(80.0, INF)
	await _until(func() -> bool: return gate.hp == gate.max_hp, "repair the inner gate under the bridge")
	# Cover all approach columns to the next job, then reopen them after landing.
	var roof := AsterArt.collider(game, Vector3(24, .4, 17), service._service_point(wall) + Vector3.UP * 1.5, AsterArt.SOLID)
	await physics_frame
	wall.damage(50.0, INF)
	game.core.damage(50.0, INF)
	await _until(func() -> bool: return game.core.hp == game.core.max_hp, "take a reachable lower priority repair")
	await _until(_at_home, "return despite the unreachable assignment")
	_check(wall.hp < wall.max_hp, "the covered section still needs work")
	roof.queue_free()
	await physics_frame
	await _until(func() -> bool: return wall.hp == wall.max_hp, "retry after the route reopens")
	await _until(_at_home, "park again after the retry")

func _mass_rebuild() -> void:
	for wall: AsterStructure in game.walls:
		wall.damage(wall.max_hp, INF)
	for turret: AsterTurret in game.turrets:
		turret.damage(turret.max_hp, INF)
	game.core.damage(290.0, INF)
	for robot in service.robots:
		robot.damage(42.0, INF)
	var start := Engine.get_physics_frames()
	await _until(_all_restored, "repair all defenses and return the damaged crew", 54000)
	print("ASTER MASS REBUILD frames=", Engine.get_physics_frames() - start)

func _all_restored() -> bool:
	if not _at_home():
		return false
	for target: Node3D in game.walls + game.turrets + [game.core] + service.robots:
		if target.hp != target.max_hp or (target is AsterStructure and not target.blocking):
			return false
	return true

func _at_home() -> bool:
	for robot in service.robots:
		if robot.assignment != null or robot.is_traveling() or robot.working or robot.servicing:
			return false
		if robot.global_position.distance_to(service._parking_spot(robot.parking_slot)) > .05:
			return false
	return true

func _until(done: Callable, label: String, limit := 3600) -> void:
	for frame in limit:
		service.tick(DT)
		for wall: AsterStructure in game.walls:
			wall.tick(DT)
		await physics_frame
		if done.call():
			break
	_check(done.call(), label)

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)
		for robot in service.robots:
			printerr(robot.title, " at ", robot.global_position, " assignment=", robot.assignment)
