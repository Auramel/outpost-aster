extends SceneTree

const DT := 1. / 60.
const Payload = AsterTurretTuning.Payload
const View := preload("res://scripts/swarm_march_view.gd")
var trial := preload("res://scripts/swarm_battle.gd").new()
var pool := trial.pool
var game: Node
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", label)

func _run() -> void:
	seed(71)
	game = load("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	game.player.set_physics_process(false)
	for i in 4:
		await physics_frame
	trial.game = game
	trial.assault = game.assault
	trial.full_native = true
	trial.native = true
	trial.count = 3
	trial.space = game.get_world_3d()
	node_added.connect(trial._audit)
	if trial._populate():
		await _exercise()
	else:
		_check(false, "population")
	_check(trial.actors == 0 and trial.areas == 0 and trial.bodies == 0 and game.assault.enemies.is_empty(), "no individual actors")
	trial.space.remove_meta(&"swarm_battle")
	trial.space.remove_meta(&"swarm_routes")
	game.assault.battle_trial = null
	trial.free()
	failures += await preload("res://tests/match_teardown.gd").finish(self, game)
	print("SWARM WEAPONS failures=", failures)
	quit(int(failures > 0))

func _exercise() -> void:
	_check(game.assault.spawn_enemy(Vector3(0, 0, 65)) == null, "trial refuses individual spawns")
	var first := pool.handle(0)
	var second := pool.handle(1)
	var third := pool.handle(2)
	for i in 3:
		var at := Vector3(i * 3, 0, 60.)
		at.y = AsterTerrain.surface_height(at.x, at.z) + .025
		pool.route_resume(pool.handle(i), at, -1)
	pool.reindex()
	var contact := pool.track(first)[0]
	var origin := contact + Vector3.UP * 5.
	var end := contact - Vector3.UP * 2.
	var mask := AsterArt.SOLID | AsterArt.ENEMY
	var cover := AsterArt.collider(game, Vector3(3., .2, 3.), contact + Vector3.UP * 2., AsterArt.SOLID)
	await physics_frame
	var hit := AsterBallistics.trace(trial.space, origin, end, mask)
	_check(not hit.is_empty() and not hit.has("swarm_id"), "cover before triangles")
	var hp := pool.health(first)
	trial.splash(origin, Vector3.UP, 100., 8., INF, game.player)
	_check(pool.health(first) == hp, "explosion behind cover")
	cover.free()
	await physics_frame
	hit = AsterBallistics.trace(trial.space, origin, end, mask)
	_check(hit.get("swarm_id") == first, "first exposed surface")
	var day := []
	for surface in trial.view._surfaces:
		day.append([surface.shader, surface.get_shader_parameter("paint"), surface.get_shader_parameter("detail")])
	game.player.thermal_enabled = true
	game.hud.sync_thermal()
	_check(day.size() == 2 and pool.resolve(first) == 0, "shell and joints keep their target")
	for i in day.size():
		var thermal := View.HOT_SHELL if day[i][0] == View.SHELL else View.HOT_JOINT
		_check(trial.view._surfaces[i].shader == thermal, "thermal on")
	game.player.thermal_enabled = false
	game.hud.sync_thermal()
	for i in day.size():
		var surface: ShaderMaterial = trial.view._surfaces[i]
		_check(surface.shader == day[i][0] and surface.get_shader_parameter("paint") == day[i][1] and
			surface.get_shader_parameter("detail") == day[i][2], "thermal off, textures retained")
	var gun: AsterTurret = game.turrets[0]
	var rounds: AsterBallistics = game.ballistics
	rounds.fire(origin, Vector3.DOWN, 9., 10., true, Vector3.ZERO, Vector3.ZERO, 0., false, INF, Payload.INCENDIARY, gun, false)
	for i in 5:
		rounds.tick(DT)
	_check(pool.health(first) < hp and not pool.embers(PackedInt64Array([first]))[1].is_zero_approx(), "incendiary projectile")
	var credits: int = game.combat_points
	rounds.fire(origin, Vector3.DOWN, 9., 999., true, Vector3.ZERO, Vector3.ZERO, 0., true, INF, Payload.PIERCING, gun, false)
	for i in 5:
		rounds.tick(DT)
	_check(pool.track(first).is_empty() and game.kills == 1 and game.combat_points > credits, "gauss kill and payout")
	credits = game.combat_points
	trial.bullet(hit, 999., INF, gun)
	_check(game.kills == 1 and game.combat_points == credits, "stale contact no payout")
	contact = pool.track(second)[0]
	hp = pool.health(second)
	rounds.fire_rocket(contact + Vector3.UP * 5., contact, 24., 2.8, INF, Payload.CLUSTER, gun)
	for i in 110:
		rounds.tick(DT)
	_check(pool.health(second) < hp and pool.health(second) > 0., "cluster rocket")
	hp = pool.health(third)
	contact = pool.track(third)[0]
	rounds.fire(contact + Vector3.UP * 5., Vector3.DOWN, 9., 30., true, Vector3.ZERO, Vector3.ZERO,
		2.5, false, INF, Payload.HIGH_EXPLOSIVE, gun, false)
	for i in 10:
		rounds.tick(DT)
	_check(pool.health(third) < hp, "high explosive shell")
	trial.orbital(contact, 12., game.orbital)
	trial.orbital(contact, 12., game.orbital)
	_check(trial.pending == 0 and game.kills == 3 and pool.population()[0] == 0, "orbital only once")
	_check(gun.ready_to_fire(), "loaded turret before rescan")
	gun._swarm_id = first
	gun._search = 1.
	gun.tick(DT, [])
	_check(gun._swarm_id == 0 and gun.shots_fired == 0, "dead target dropped between scans")
	pool.decay(AsterBug.FALL_TIME + .1)
	var starts := PackedVector3Array([Vector3(0, 0, 60)])
	var goals := PackedVector3Array([Vector3(0, 0, 35)])
	_check(pool.reinforce(starts, goals, PackedVector3Array([Vector3(.2, 0, 1)]),
		PackedVector2Array([Vector2.ZERO]), AsterRedCanyon.CAVE_THROAT_DEPTH), "reuse a fallen slot")
	trial.pending += 1
	trial.reserves += 1
	pool.reindex()
	var fresh := pool.handle(0)
	_check(fresh != first and pool.resolve(first) == -1 and pool.resolve(fresh) == 0, "fresh generation")
	var hits := trial.native_hits
	trial.bullet(hit, 999., INF, gun)
	_check(trial.native_hits == hits, "rejected event excluded from hits")
	trial.damage.ignite(first, hit.position, hit.normal, gun)
	for i in 60:
		trial.damage.advance(DT)
	_check(pool.health(fresh) == game.balance.ground_hp and game.kills == 3, "stale round and ignition rejected")
	_check(not pool.route_resume(first, Vector3.ZERO, -1) and pool.track(fresh)[0].z == 60., "stale movement rejected")
	var next := AsterBallistics.trace(trial.space, origin, end, mask)
	_check(next.get("swarm_id") == fresh, "new generation is targetable")
