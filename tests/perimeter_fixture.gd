extends RefCounted

# Artwork and attribution fixtures skip flight time, but still use the real
# dispatch, pickup, installation and completion handlers.
static func arrive(robot: AsterEngineer) -> void:
	if robot.is_traveling():
		robot.global_position = robot._route[-1]
		robot._step = robot._route.size()

static func finish(game: Node) -> bool:
	var support = game.support
	var fleet: AsterEngineering = game.engineering
	for pass_index in support.sites.size() * 2:
		if support.pending.is_empty():
			break
		fleet._update_orders()
		for robot in fleet.robots:
			if robot.mine_slot < 0:
				continue
			arrive(robot)
			if not robot.mine_cargo:
				robot.tick(robot.Perimeter.LOAD_TIME)
			if robot.mine_cargo:
				arrive(robot)
				robot.tick(robot.Perimeter.INSTALL_TIME)
	return support.mine_count() > 0 and support.mine_count() == support.sites.size()

static func populate(game: Node) -> bool:
	game.support.tick(0.)
	return game.support.order_mines(game.support.quote()) and finish(game)
