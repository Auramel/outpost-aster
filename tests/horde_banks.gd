extends "res://tests/canyon_sand_step.gd"

func _run() -> void:
	seed(71)
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	assault = game.assault
	assault.regular_enabled = false
	assault.horde.schedule(600., 71)
	for i in 145:
		await physics_frame
	var bugs: Array[AsterBug] = []
	for bank: Vector2 in [Vector2(-47.69,492.71), Vector2(-44.92,226.24)]:
		var actor := _spawn(bank.x,bank.y,Kind.GROUND)
		actor.horde_number = 1
		var point := actor.global_position
		var path := assault.horde.escape(actor, actor._rock_clearance(), 1)
		print("BANK start=",point," path=",path.slice(0,3))
		_check(not path.is_empty(),"no exit from %s" % point)
		if path.is_empty():
			continue
		actor.set_entry_path(path)
		bugs.append(actor)
	for i in 540:
		await physics_frame
		for actor in bugs:
			actor._follow_entry(DT)
	for actor in bugs:
		print("BANK end=",actor.global_position)
		_check(actor.global_position.z < (478. if actor.global_position.z > 350. else 212.),"bank still blocked")
	failures += await preload("res://tests/match_teardown.gd").finish(self, game)
	quit(int(failures > 0))
