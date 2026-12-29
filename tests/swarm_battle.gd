extends SceneTree

const Trial := preload("res://scripts/swarm_battle.gd")
const DT := 1. / 60.
const Zone := AsterDamage.Zone
var game: Node
var failures := 0
var checks := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)

func _run() -> void:
	game = load("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	game.player.set_physics_process(false)
	for i in 4:
		await physics_frame
	var trial := Trial.new()
	trial.game = game
	trial.assault = game.assault
	_batch(trial)
	var at := Vector3(0, .1, 45)
	var old: AsterBug = game.assault.spawn_enemy(at)
	old.set_physics_process(false)
	game.assault.battle_trial = trial
	_contact(trial)
	await _rock(trial)
	var bug: AsterBug = game.assault.spawn_enemy(at)
	bug.set_physics_process(false)
	for x in [-15., -4., 0., 8., 14.]:
		bug.position.x = x
		old.position.x = x
		for inner in [false, true]:
			_check(bug._choose_wall(inner) == old._choose_wall(inner), "wall at %s" % x)
	bug.position = old.position
	var center := bug.hit_point()
	var direct := bug.direct_contact(center + Vector3.UP * 3., center - Vector3.UP * 2.)
	_check(not direct.is_empty(), "first surface")
	_check(bug.direct_contact(center + Vector3.UP * 3., center + Vector3.UP * 2.).is_empty(), "open segment")
	var before := bug.hp
	_check(bug.damage(.5, center, Vector3.UP) and is_equal_approx(before - bug.hp, .5 * AsterDamage.MIN_FRACTION), "glance")
	before = bug.hp
	bug.damage(2., center, Vector3.UP, INF)
	_check(is_equal_approx(before - bug.hp, 2.) and bug._bleed_time > 0., "penetration and blood")
	bug.ignite()
	before = bug.hp
	bug._tick_burn(game.balance.incendiary_tick_period + DT)
	_check(bug.hp < before, "burn")
	bug._burn_left = 0.
	for i in bug._organs.size():
		var organ := bug._organs[i]
		if organ.zone == Zone.LEG:
			bug.damage(organ.hp, Vector3.INF, Vector3.UP, INF, i)
			_check(bug._leg_speed_factor() < 1., "leg wound")
			break
	var player: AsterPlayer = game.player
	var base := player.global_position
	player.global_position = bug.global_position + Vector3.RIGHT * .88
	bug._sight_left = 0.
	bug._update_player_sight(DT)
	_check(bug._player_visible and bug._player_search_left > 0., "player sight")
	bug._attack = 0.
	_check(bug._engage_player(DT) and bug._attack_target == player, "player windup")
	player.global_position = base
	bug._sight_left = 0.
	bug._update_player_sight(DT)
	_check(not bug._player_visible and bug._player_search_left > 0., "last player position")
	bug._player_search_left = 0.
	bug._attack_target = null
	var robot: Node3D = game.engineering.robots[0]
	var origin := robot.global_position
	bug.state = &"inside"
	bug.global_position = Vector3(0, 7.12, -1.)
	robot.global_position = bug.global_position + Vector3.RIGHT * .9
	bug._attack = 0.
	var initial: float = robot.hp
	_check(bug._engage_engineer(DT) and bug._attack_target == robot and robot.hp == initial, "KSM windup")
	bug._windup_left = 0.
	bug._engage_engineer(DT)
	_check(robot.hp < initial, "KSM strike")
	var full: float = initial - robot.hp
	for i in bug._organs.size():
		if bug._organs[i].zone == Zone.TAIL:
			bug.damage(bug._organs[i].hp, Vector3.INF, Vector3.UP, INF, i)
			break
	initial = robot.hp
	bug._attack = 0.
	bug._hit(robot)
	bug._windup_left = 0.
	bug._hit(robot)
	_check(bug._tail_disabled and initial - robot.hp < full and robot.hp < initial, "claws after tail loss")
	robot.global_position = origin
	var turret: AsterTurret = game.turrets[0]
	bug.wall = turret.wall
	bug.state = &"ledge"
	bug._attack = 0.
	bug._attack_target = null
	bug.global_position = turret.global_position
	bug._ledge(DT)
	_check(bug._attack_target is AsterTurret, "ledge turret")
	var gate: AsterStructure = game.outer_gate
	gate.damage(1e6, INF)
	bug.wall = gate
	bug.state = &"cross"
	bug.global_position = bug._wall_point(-2.4)
	bug._cross_wall(DT)
	_check(bug._past_outwork and bug.wall == game.gate and bug.state == &"approach", "gate breach")
	bug.state = &"cross"
	bug.global_position = bug._wall_point(.20)
	bug._cross_wall(DT)
	_check(bug.state == &"approach", "closed inner gate")
	game.gate.damage(1e6, INF)
	bug.global_position = bug._wall_point(-2.4)
	bug.state = &"cross"
	bug._cross_wall(DT)
	_check(bug.state == &"inside", "courtyard")
	var wall: AsterStructure = game.walls[0]
	bug._attack = 0.
	bug._attack_target = null
	bug.position = game.core.global_position + Vector3.BACK * 1.05
	bug._attack_core(DT)
	_check(bug._attack_target == game.core, "airlock")
	bug.wall = wall
	var start := AsterTerrain.ramp_point(wall, AsterTerrain.RAMP_START)
	bug.global_position = start
	for i in 20:
		bug._move_on_platform(wall, AsterTerrain.ramp_depth(wall, bug.global_position), 1.36, DT)
	_check(bug.global_position.y > start.y + .05, "ramp ascent")
	var top := bug.global_position.y
	for i in 20:
		bug._move_on_platform(wall, AsterTerrain.ramp_depth(wall, bug.global_position), AsterTerrain.RAMP_START, DT)
	_check(bug.global_position.y < top and absf(bug.global_position.y - start.y) < .05, "ramp descent")
	bug.state = &"ledge"
	bug.global_position = wall.global_position - wall.outward * AsterStructure.INSIDE_CLEARANCE + Vector3.UP * 4.
	wall.damage(1e6, INF)
	bug._ledge(DT)
	_check(bug.state == &"drop", "leave ledge")
	bug.global_position = Vector3(0, AsterTerrain.surface_height(0, 45.) + 3., 45.)
	var height := bug.global_position.y
	bug._drop(DT)
	_check(bug.global_position.y < height, "jump down")
	var kills: int = game.kills
	var money: int = game.combat_points
	bug.damage(1e6, Vector3.INF, Vector3.UP, INF)
	bug.damage(1e6, Vector3.INF, Vector3.UP, INF)
	_check(game.kills == kills + 1 and game.combat_points > money, "single kill and payout")
	height = bug.global_position.y
	for i in 12:
		await physics_frame
	_check(bug.global_position.y < height, "corpse falls in flight")
	game.assault.battle_trial = null
	trial.free()
	game.environment_audio.stop_all()
	game.queue_free()
	current_scene = null
	for i in 30:
		await process_frame
	print("BATTLE CHECKS ", checks, " failures=", failures)
	quit(int(failures > 0))

func _rock(trial: Node) -> void:
	var sand: AsterRedCanyon.SandStep = game.get_meta(AsterRedCanyon.SAND_STEP)
	var group: AsterSwarmMarch = trial.pool
	var spacing := Vector3(AsterAssault.CELL_SIZE, AsterAssault.SPACING, AsterAssault.TANK_SPACING)
	var goal := Vector3(0, 0, 153)
	var start := Vector3(0, 0, 170)
	group.setup(sand.faces, PackedVector3Array([start]), PackedVector3Array([goal]), PackedFloat32Array([0.]), game.balance.ground_speed, spacing)
	group.battle(game.get_world_3d(), sand._clearance, PackedFloat32Array([1.]), AsterRedCanyon.CAVE_THROAT_DEPTH, AsterBalance.MARCH_COMBAT_RADIUS)
	var stone := AsterArt.collider(game, Vector3(2., 6., 1.), group.positions()[0] + Vector3.FORWARD * 1.15, AsterArt.SOLID | AsterArt.SPAWN_SCREEN)
	stone.set_meta(&"assault_rock", true)
	await physics_frame
	var contacts := group.approach(DT, Vector3.ZERO, 27.)
	_check(contacts.has(0), "solid handoff before collision")
	var p := group.positions()[0]
	var route: PackedVector3Array = game.assault.rock_detour(p, goal, Vector3.BACK, .63)
	_check(not route.is_empty() and absf(route[0].x) > 1., "rock detour")
	stone.queue_free()

func _contact(trial: Node) -> void:
	# Same-frame direct hit before a new Area3D can enter the broad phase.
	var space: World3D = game.get_world_3d()
	space.set_meta(&"swarm_battle", trial)
	trial.pending = 1
	trial.step = 31
	var center: Vector3 = trial.pool.aim(2)[0]
	var mask := AsterArt.ENEMY
	var hit := AsterBallistics.trace(space, center + Vector3.UP * 3., center - Vector3.UP * 2., mask)
	_check(not hit.is_empty() and hit.collider is AsterBug and hit.has("surface"), "precise hit on pooled runner")
	_check(trial.pending == 0 and trial.pool.aim(2).is_empty(), "promoted once")
	if not hit.is_empty():
		var victim: AsterBug = hit.collider
		victim.set_physics_process(false)
		var hp := victim.hp
		game.artillery_impact(victim.hit_point() + Vector3.UP * .3, Vector3.UP, 20., 2., false, INF)
		_check(victim.hp < hp, "explosion against promoted runner")
		victim.damage(1e6, Vector3.INF, Vector3.UP, INF)
		_check(trial.sources.size() == 1, "promoted death")
	space.remove_meta(&"swarm_battle")

func _batch(trial: Node) -> void:
	var sand: AsterRedCanyon.SandStep = game.get_meta(AsterRedCanyon.SAND_STEP)
	var group: AsterSwarmMarch = trial.pool
	var starts := PackedVector3Array([Vector3(0, 0, 170), Vector3(8, 0, 170), Vector3(0, 0, 260)])
	var goals := PackedVector3Array([Vector3(0, 0, 70), Vector3(8, 0, 70), Vector3(0, 0, 70)])
	var spacing := Vector3(AsterAssault.CELL_SIZE, AsterAssault.SPACING, AsterAssault.TANK_SPACING)
	var phases := PackedFloat32Array([0., .18, .35])
	trial.offsets = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	trial.goals = goals
	trial.phases = phases
	_check(group.setup(sand.faces, starts, goals, phases, game.balance.ground_speed, spacing), "cohort")
	# Start the third walker 14 metres beyond its cave exit to exercise
	# full acceleration without walking through an entire cave first.
	_check(group.battle(game.get_world_3d(), sand._clearance, PackedFloat32Array([1., 1., 2.]), -14., AsterBalance.MARCH_COMBAT_RADIUS), "combat mode")
	var first := group.positions()
	group.approach(DT, Vector3.ZERO, 27.)
	var after := group.positions()
	_check(after[0].z < first[0].z and first[2].z - after[2].z > .1, "march acceleration")
	var at := group.aim(0)[0]
	_check(group.along(at - Vector3.UP, at + Vector3.UP, 4., false) == PackedInt32Array([0]), "segment candidates")
	var state := group.transfer(0)
	_check(state[0] == after[0] and state[3].x > 0. and state[4].z < 0., "pose and motion transfer")
	_check(group.transfer(0).is_empty() and group.aim(0).is_empty(), "one owner")
	_check(group.orbital(after[1], 2., AsterBug.FALL_TIME) == PackedInt32Array([1]), "orbital impact")
	_check(group.orbital(after[1], 2., AsterBug.FALL_TIME).is_empty(), "orbital duplicate")
	_check(group.instances()[29] == 1. and group.falling_count() == 1, "GPU death pose")
	for i in 30:
		group.approach(DT, Vector3.ZERO, 27.)
	_check(group.falling_count() == 0 and group.instances()[29] == 0., "corpse cleanup")
