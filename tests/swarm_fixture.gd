extends SceneTree

const K = AsterBug.Kind
const DT := 1. / 60.
class Trial extends "res://scripts/swarm_battle.gd":
	var log_events: Array[Dictionary] = []

	func _ready() -> void:
		set_process(false)
		set_physics_process(false)

	func role_event(event: Dictionary) -> void:
		log_events.append(event)
		super.role_event(event)

var game: Node
var trial: Trial
var pool := AsterSwarmMarch.new()
const GROUND := preload("res://scripts/swarm_ground.gd")
var ground: GROUND
const DAMAGE := preload("res://scripts/swarm_damage.gd")
var damage: DAMAGE
const ROUTES := preload("res://scripts/swarm_routes.gd")
var routes: ROUTES
const VIEW := preload("res://scripts/swarm_march_view.gd")
var view: VIEW
var failures := 0
var checks := 0
var event_log: Array[Dictionary] = []

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	game = preload("res://scenes/outpost.tscn").instantiate()
	game.balance = game.balance.duplicate()
	game.balance.initial_turrets = PackedInt32Array([6, 1, 2, 4])
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	game.player.set_physics_process(false)
	game.ammo_fleet.process_mode = Node.PROCESS_MODE_DISABLED
	for gun: AsterTurret in game.turrets:
		gun.rounds = 0
	for frame in 4:
		await physics_frame
	await exercise()
	_release()
	ground = null
	damage = null
	routes = null
	pool = null
	event_log.clear()
	failures += await preload("res://tests/match_teardown.gd").finish(self, game)
	print("ASTER NATIVE ", get_script().resource_path, " checks=", checks, " failures=", failures)
	quit(int(failures > 0 or checks == 0))

func exercise() -> void:
	check(false, "choose a fixture")

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)
	else:
		print("PASS ", label)

func _release() -> void:
	if not is_instance_valid(trial):
		return
	check(trial.actors + trial.bodies + trial.areas == 0 and game.assault.enemies.is_empty(), "native only")
	ground.roles.close()
	game.assault.battle_trial = null
	game.assault.guard_count = 0
	game.assault._guard_due.clear()
	trial.free()
	for child in game.get_children():
		if child is AsterBugProjectile:
			child.free()

func spawn(kinds: Array, points: Array, held := false, approach := PackedFloat32Array()) -> bool:
	_release()
	trial = Trial.new()
	trial.full_native = true
	trial.native = true
	trial.mixed = true
	trial.count = kinds.size()
	trial.pool = pool
	trial.game = game
	trial.assault = game.assault
	trial.space = game.get_world_3d()
	game.add_child(trial)
	node_added.connect(trial._audit)
	ground = trial.ground
	ground.air.approach_lanes = approach
	ground.kinds = PackedInt32Array(kinds)
	ground.capacities.resize(ground.TYPES)
	ground.posts = held and K.REAPER in kinds
	ground.arrival = held and K.SUPER_TANK in kinds
	event_log = trial.log_events
	damage = trial.damage
	routes = trial.routes
	var rates := PackedFloat32Array()
	for i in kinds.size():
		ground.capacities[kinds[i]] += 1
		var x := approach[i] if i < approach.size() else float(points[i].x)
		trial.goals.append(Vector3(x, 0, AsterTerrain.FLANK_PASS_Z))
		trial.phases.append(0.)
		trial.offsets.append(Vector2.ZERO)
		rates.append(1.)
	var ok := trial.install_native(PackedVector3Array(points), rates)
	view = trial.view
	check(ok, "native roster " + str(kinds))
	return ok

func at(x: float, z: float) -> Vector3:
	return Vector3(x, AsterTerrain.surface_height(x, z) + .04, z)

func tick(n := 1) -> void:
	for i in n:
		pool.decay(DT)
		damage.advance(DT)
		ground.roles.before_step()
		routes.advance(DT)
		ground.roles.after_step()
		pool.reindex()

func id(kind: int, index := 0) -> int:
	var handles := pool.role_handles(kind)
	return handles[index] if handles.size() > index else 0

func info(kind: int, index := 0) -> Dictionary:
	return pool.role_info(id(kind, index))

func cut(handle: int, organ: int) -> void:
	var data: Dictionary = ground.stats[pool.kind_of(handle)]
	var part: int = data.organs.find(organ)
	if part < 0 or organ < 0:
		check(false, "missing organ " + str(organ))
		return
	damage.hit(handle, part, data.dmg_strength[organ] + .1, Vector3.INF, Vector3.UP, INF)

func _probe(handle: int, part: int, mesh: Mesh, pose: Transform3D) -> bool:
	if not pose.origin.is_finite():
		return false
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for i in range(0, indices.size(), 3):
		var a := pose * vertices[indices[i]]
		var b := pose * vertices[indices[i+1]]
		var c := pose * vertices[indices[i+2]]
		var normal := (b - a).cross(c - a)
		if normal.length_squared() < .000000001:
			continue
		var p := (a + b + c) / 3.
		var step := normal.normalized() * .004
		var hit := pool.trace(p + step, p - step)
		if hit.get("swarm_id", 0) == handle and hit.part == part:
			return hit.organ == ground.stats[pool.kind_of(handle)].organs[part] and p.distance_to(hit.position) < .005
	return false
