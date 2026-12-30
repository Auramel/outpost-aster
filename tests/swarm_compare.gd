extends SceneTree
# One world per backend. The Python driver starts both from the same seed.
const Battle := preload("res://scripts/swarm_battle.gd")
var trial: Battle

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	trial = Battle.new()
	root.add_child(trial)
	while not trial.active:
		await physics_frame
	var kind := trial.ground.kinds[0]
	var states := {}
	var initial := _sample()
	var positions := []
	var next := 1
	while trial.step < 360:
		await physics_frame
		var row := _sample()
		if not states.has(row.state):
			states[row.state] = trial.step
		if trial.step >= next:
			positions.append(row)
			next += 60
	var out := {"kind":kind, "native":trial.full_native, "initial":initial, "seen":states,
		"rows":positions, "events":trial.ground.events, "bodies":trial.bodies,
		"actors":trial.actors, "areas":trial.areas, "kills":trial.game.kills}
	print("GROUND PAIR ", JSON.stringify(out))
	trial._shutdown.call_deferred()

func _sample() -> Dictionary:
	var p := Vector3.ZERO
	var hp := 0.
	var state := "dead"
	if trial.full_native:
		var handle := trial.pool.handle(0)
		if handle:
			p = trial.pool.positions()[0]
			hp = trial.pool.health(handle)
			if trial.ground.air.active:
				state = trial.pool.flight_info(handle).mode
			else:
				state = trial.pool.role_info(handle).state
	elif not trial.assault.enemies.is_empty() and trial.assault.enemies[0].kind == trial.ground.kinds[0]:
		var bug := trial.assault.enemies[0]
		p = bug.global_position
		hp = bug.hp
		state = str(bug.state)
		if kind_is_throwing(bug):
			state = "crusher_throw"
	return {"step":trial.step, "state":state, "x":p.x, "y":p.y, "z":p.z, "hp":hp}


func kind_is_throwing(bug: AsterBug) -> bool:
	return bug.kind == AsterBug.Kind.SUPER_TANK and bug._throw_left > 0.
