extends SceneTree

const DT := 1. / 60.
const INSIDE := 4
const DROP := 8
class Rig extends "res://scripts/swarm_march_view.gd":
	var leg := -1
	var tail := -1

	func _rig(model: AsterBug, image: Image, march: Object) -> bool:
		for i in model._parts.size():
			match model._parts[i].organ:
				0: tail = i
				1: leg = i
		return super._rig(model, image, march)

var game: Node
var pool := AsterSwarmMarch.new()
var routes := preload("res://scripts/swarm_routes.gd").new()
var id := 0
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label, " at=", pool.positions(), " route=", pool.route_info(0))

func _start(at: Vector3, goal: Vector3) -> void:
	var sand: AsterRedCanyon.SandStep = game.get_meta(AsterRedCanyon.SAND_STEP)
	var spacing := Vector3(AsterAssault.CELL_SIZE, AsterAssault.SPACING, AsterAssault.TANK_SPACING)
	var previous := id
	_check(pool.setup(sand.faces, PackedVector3Array([at]), PackedVector3Array([goal]),
		PackedFloat32Array([0.]), game.balance.ground_speed, spacing), "one native walker")
	_check(pool.battle(game.get_world_3d(), sand._clearance, PackedFloat32Array([1.]),
		AsterRedCanyon.CAVE_THROAT_DEPTH, AsterBalance.MARCH_COMBAT_RADIUS), "world")
	routes.setup(game, pool, PackedVector2Array([Vector2.ZERO]))
	pool.reindex()
	id = pool.handle(0)
	_check(id > 0 and not pool.route_resume(previous, at, -1), "old generation rejected")

func _move(count: int) -> void:
	for i in count:
		routes.advance(DT)
		pool.reindex()

func _wounds() -> void:
	var view := Rig.new()
	game.add_child(view)
	_check(view.setup(game, 1, true, pool) and view.leg >= 0 and view.tail >= 0, "R2 organ map")
	var damage := preload("res://scripts/swarm_damage.gd").new()
	damage.setup(game, pool)
	var start := pool.positions()[0]
	_move(10)
	var normal := start.z - pool.positions()[0].z
	pool.route_resume(id, start, -1)
	damage.hit(id, view.leg, game.balance.leg_hp, Vector3.INF, Vector3.UP, INF)
	_move(10)
	var slow := start.z - pool.positions()[0].z
	_check(slow > 0. and absf(slow / normal - (1. - game.balance.leg_speed_loss / 6.)) < .003, "leg slows march")
	var robot: Node3D = game.engineering.robots[0]
	var home := robot.global_position
	var at := Vector3(0, 7.12, -1)
	robot.global_position = at + Vector3.RIGHT * .9
	pool.route_resume(id, at, -1)
	var hp: float = robot.hp
	_move(15)
	var full: float = hp - robot.hp
	damage.hit(id, view.tail, game.balance.tail_hp, Vector3.INF, Vector3.UP, INF)
	pool.route_resume(id, at, -1)
	hp = robot.hp
	_move(15)
	_check(robot.hp < hp and hp - robot.hp < full, "weaker strike without tail")
	robot.global_position = home
	view.free()

func _run() -> void:
	seed(71)
	game = load("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	game.player.set_physics_process(false)
	game.player.global_position = Vector3(80, 10, 0)
	for i in 4:
		await physics_frame
	_start(Vector3(0, 0, 170), Vector3(0, 0, 153))
	var stone := AsterArt.collider(game, Vector3(2., 6., 1.), pool.positions()[0] + Vector3.FORWARD * 1.15, AsterArt.SOLID | AsterArt.SPAWN_SCREEN)
	stone.set_meta(&"assault_rock", true)
	await physics_frame
	var crossed := false
	var clipped := false
	for i in 420:
		_move(1)
		var p := pool.positions()[0] - stone.global_position
		if absf(p.z) < .5:
			crossed = true
			clipped = clipped or absf(p.x) < 1.51
	_check(crossed and not clipped and pool.positions()[0].z < 154., "stone detour without clipping")
	stone.queue_free()
	_start(Vector3(0, 0, 170), Vector3(0, 0, 153))
	var obstacle := AsterArt.collider(game, Vector3(2., 6., 1.), pool.positions()[0] + Vector3.RIGHT * 8., AsterArt.TANK)
	await physics_frame
	_move(3)
	obstacle.global_position = pool.positions()[0] + Vector3.FORWARD * 1.15
	await physics_frame
	_move(12)
	_check(pool.positions()[0].z - obstacle.global_position.z >= 1.01, "moving obstacle blocks a previously free lane")
	var stop := pool.positions()[0]
	obstacle.global_position.x += 8.
	await physics_frame
	_move(30)
	_check(pool.positions()[0].z < stop.z - 1.5, "lane reopens after obstacle leaves")
	obstacle.queue_free()
	# The eastern ridge intersected one original formation slot at seed 71.
	_start(Vector3(20.99413, 0, 57.041), Vector3(20.99413, 0, AsterTerrain.FLANK_PASS_Z))
	_move(240)
	_check(pool.positions()[0].z < 54., "clear eastern ridge")
	# Seed 71. A bypass can turn across a notch between two steep
	# rock faces, leaving a narrow exit between the first slide angles.
	_start(Vector3(14.75151, 0, 85.77125), Vector3(20, 0, 80))
	var last := pool.positions()[0]
	var longest := 0.
	for i in 480:
		_move(1)
		var point := pool.positions()[0]
		longest = maxf(longest, AsterArt.horizontal(point - last).length())
		last = point
	_check(pool.handle(0) == id and longest <= game.balance.ground_speed * DT + .00001, "continuous rock bypass")
	_check(last.z < 80., "leave rock notch and pass waypoint")
	_start(Vector3(0, 0, 45), Vector3(0, 0, 25.5))
	var player: AsterPlayer = game.player
	player.global_position = pool.positions()[0] + Vector3.RIGHT * .85
	var hp := player.hp
	_move(14)
	_check(pool.route_info(0).y == 0. and player.hp == hp, "initial attack delay")
	_move(2)
	_check(pool.route_info(0).y > 0 and player.hp == hp, "player windup")
	_move(13)
	_check(pool.route_info(0).z > 0 and player.hp < hp, "player strike")
	hp = player.hp
	_move(10)
	_check(player.hp == hp, "recovery")
	player.global_position = Vector3(80, 10, 0)
	for robot: Node3D in game.engineering.robots + game.ammo_fleet.drones:
		var home := robot.global_position
		var point := Vector3(0, 7.12, -1)
		robot.global_position = point + Vector3.RIGHT * .9
		pool.route_resume(id, point, -1)
		var initial: float = robot.hp
		_move(15)
		_check(robot.hp < initial, "support strike " + String(robot.name))
		robot.global_position = home
	_start(Vector3(0, 0, 45), Vector3(0, 0, 25.5))
	_wounds()
	var gun: AsterTurret = game.turrets[0]
	var same_wall: int = game.walls.find(gun.wall)
	pool.route_resume(id, gun.global_position, same_wall)
	_move(1)
	_check(pool.route_info(0).y > 0., "ledge turret windup")
	hp = gun.hp
	_move(13)
	_check(gun.hp < hp, "ledge turret strike")
	var wall: AsterStructure = game.get_node("Outwork02")
	var rival: AsterStructure = game.get_node("Outwork03")
	var fork := Vector3((wall.global_position.x + rival.global_position.x) * .5 + .2, 0, 31)
	_start(fork, fork)
	_move(3)
	_check(pool.positions()[0].x > fork.x, "closer intact wall")
	wall.damage(wall.max_hp * .25, INF)
	_start(fork, fork)
	_move(3)
	_check(pool.positions()[0].x < fork.x, "weaker wall takes priority")
	wall.damage(1e6, INF)
	await physics_frame
	pool.route_resume(id, Vector3(-12.4, .05, 19.0), -1)
	wall.repair(1e6)
	wall.tick(DT)
	_check(not wall.blocking, "occupied buttress blocks restoration")
	pool.route_resume(id, wall.global_position + wall.outward * 1.2 + Vector3.UP * .05, -1)
	wall.tick(DT)
	_check(wall.blocking, "clear wall restored")
	wall.damage(1e6, INF)
	var edge := wall.global_position - wall.outward * AsterStructure.INSIDE_CLEARANCE + Vector3.UP * 4.
	pool.route_resume(id, edge, game.walls.find(wall))
	_move(1)
	_check(pool.route_info(0).x == DROP, "leave ledge")
	_move(1)
	_check(pool.positions()[0].y < edge.y, "fall")
	var main: AsterStructure = game.get_node("MainWall02")
	main.damage(1e6, INF)
	await physics_frame
	_start(Vector3(wall.global_position.x, 0, 32), Vector3(wall.global_position.x, 0, AsterTerrain.FLANK_PASS_Z))
	var returning := false
	for i in 560:
		_move(1)
		if pool.route_info(0).x == 5:
			returning = true
			break
	_check(returning, "terrace directs walker back to transit")
	var outer: AsterStructure = game.outer_gate
	var inner: AsterStructure = game.gate
	_start(Vector3(0, 0, 32), Vector3(0, 0, AsterTerrain.FLANK_PASS_Z))
	hp = outer.hp
	_move(330)
	_check(outer.hp < hp and pool.positions()[0].z > outer.global_position.z, "closed outer gate")
	_check(outer.toggle_gate(), "start opening")
	for i in 70:
		outer.tick(DT)
	await physics_frame
	_check(outer.gate_open, "gate open")
	for i in 80:
		_move(1)
		if absf(pool.positions()[0].z - outer.global_position.z) < .1:
			break
	_check(not outer.toggle_gate(), "occupied gate cannot close")
	hp = inner.hp
	_move(100)
	_check(inner.hp < hp and pool.positions()[0].z > inner.global_position.z, "closed inner gate")
	inner.damage(1e6, INF)
	await physics_frame
	hp = game.core.hp
	_move(680)
	_check(pool.route_info(0).x == INSIDE, "courtyard through destroyed gate")
	_check(game.core.hp < hp, "climb ramp and attack airlock")
	_check(game.assault.enemies.is_empty() and pool.handle(0) == id, "native throughout")
	game.get_world_3d().remove_meta(&"swarm_routes")
	routes = null
	pool = null
	failures += await preload("res://tests/match_teardown.gd").finish(self, game)
	print("NATIVE ROUTES ", checks, " failures=", failures)
	quit(int(failures > 0))
