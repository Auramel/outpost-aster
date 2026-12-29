extends SceneTree

const DT := 1. / 60.
class Rig extends "res://scripts/swarm_march_view.gd":
	var tail := -1

	func _rig(model: AsterBug, image: Image, march: Object) -> bool:
		for i in model._parts.size():
			if model._parts[i].organ == 0:
				tail = i
		return super._rig(model, image, march)

var trial := preload("res://scripts/swarm_battle.gd").new()
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", label)

func _run() -> void:
	seed(71)
	var game: Node = load("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	game.player.set_physics_process(false)
	game.daylight.set_clock(150., true)
	var site: AsterTurretSite = game.get_node("DREADNOUGHT_01")
	site.begin()
	site.repair(game.balance.construction_work[site.type])
	for i in 4:
		await physics_frame
	trial.game = game
	trial.full_native = true
	trial.assault = game.assault
	trial.assault.battle_trial = trial
	await _exercise(game)
	trial.assault.battle_trial = null
	trial.free()
	if game.get_world_3d().has_meta(&"swarm_routes"):
		game.get_world_3d().remove_meta(&"swarm_routes")
	failures += await preload("res://tests/match_teardown.gd").finish(self, game)
	print("SWARM CONTACTS failures=", failures)
	quit(int(failures > 0))

func _exercise(game: Node) -> void:
	var pool := trial.pool
	var sand: AsterRedCanyon.SandStep = game.get_meta(AsterRedCanyon.SAND_STEP)
	var spacing := Vector3(AsterAssault.CELL_SIZE, AsterAssault.SPACING, AsterAssault.TANK_SPACING)
	var starts := PackedVector3Array([Vector3(-12, 0, 72)])
	var goals := PackedVector3Array([Vector3(-12, 0, 40)])
	var lanes := PackedVector2Array([Vector2.ZERO])
	var rig := Rig.new()
	game.add_child(rig)
	if not pool.setup(sand.faces, starts, goals, PackedFloat32Array([.3]), game.balance.ground_speed, spacing) \
			or not pool.battle(game.get_world_3d(), sand._clearance, PackedFloat32Array([1.]),
				AsterRedCanyon.CAVE_THROAT_DEPTH, AsterBalance.MARCH_COMBAT_RADIUS) \
			or not rig.setup(game, 1, true, pool) or rig.tail < 0:
		_check(false, "native setup")
		return
	trial.view = rig
	trial.pending = 1
	trial.routes.setup(game, pool, lanes)
	trial.damage.setup(game, pool)
	trial.damage.died.connect(trial._award)
	trial.routes.advance(DT)
	pool.reindex()
	rig.update_instances(pool.instances())
	var id := pool.handle(0)
	var room: AsterCommandRoom = game.command_lift.room
	room.update_table(game.command_contacts(), game.orbital.point)
	_check(room._signals.visible_instance_count == 1 and room.plotter.contacts == [id], "command table detection")
	_check(room.plotter.swarm_positions().has(id) and game.assault.enemies.is_empty(), "map without individual actors")
	var camera := Camera3D.new()
	game.add_child(camera)
	var at := pool.track(id)[0]
	camera.global_position = at + Vector3(0, 12, 3)
	camera.look_at(at)
	await physics_frame
	var info = game.recon.contacts
	info.tick(game, camera, .12, true, true)
	_check(info.frames.has(id) and pool.bounds(id).has_volume(), "projected pose")
	if not info.frames.has(id):
		return
	info.select(info.frames[id].get_center())
	_check(info.swarm_id == id and info.path.size() >= 2 and info.description().contains("Органы целы"), "native telemetry")
	trial.damage.hit(id, rig.tail, game.balance.tail_hp, Vector3.INF, Vector3.UP, INF)
	info.tick(game, camera, .12, true, true)
	_check(not info.description().contains("Органы целы") and info.description().contains("HP"), "tail damage")
	var obstacle := AsterArt.collider(game, Vector3(6, .4, 6), at.lerp(camera.global_position, .5), AsterArt.SOLID)
	await physics_frame
	info.tick(game, camera, .12, true, true)
	_check(info.swarm_id == 0 and info.path.is_empty() and info.last_position.is_finite(), "occlusion leaves last fix")
	obstacle.free()
	await physics_frame
	info.tick(game, camera, .12, true, true)
	_check(info.frames.has(id) and info.swarm_id == 0, "no silent reacquisition")
	if not info.frames.has(id):
		return
	info.select(info.frames[id].get_center())
	trial.damage.hit(id, -1, 1e6, Vector3.INF, Vector3.UP, INF)
	_check(info.swarm_id == 0 and info.caption == "Цель уничтожена" and game.command_contacts().is_empty(), "death before next scan")
	pool.decay(AsterBug.FALL_TIME + .1)
	_check(pool.reinforce(starts, goals, PackedVector3Array([Vector3(.4, 0, 1)]), lanes, AsterRedCanyon.CAVE_THROAT_DEPTH), "reinforcement")
	pool.reindex()
	var next := pool.handle(0)
	info.tick(game, camera, .12, true, true)
	_check(next != 0 and next != id and info.frames.has(next) and info.swarm_id == 0 and not info.valid(id), "slot reuse")
	_check(not room.plotter.swarm_positions().has(id) and game.command_contacts() == [next], "fresh marker only")
