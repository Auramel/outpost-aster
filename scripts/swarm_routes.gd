extends RefCounted

var game: Node
var pool: AsterSwarmMarch
var targets: Array[Node3D] = []
var fixed := 0

func setup(scene: Node, march: AsterSwarmMarch, offsets: PackedVector2Array) -> void:
	game = scene
	pool = march
	var layout := PackedVector3Array()
	var balance: AsterBalance = game.balance
	layout.append(Vector3(balance.ground_damage, balance.claw_damage_factor, balance.bug_attack_period))
	layout.append(Vector3(AsterBug.WINDUP_TIME, AsterBug.STRIKE_TIME, AsterBug.ATTACK_REACH))
	layout.append(Vector3(balance.sight_tracking_multiplier, balance.player_search_time, AsterBug.ENGINEER_NOTICE_RANGE))
	layout.append(Vector3(AsterTerrain.FRONT_APPROACH_Z - AsterTerrain.FRONT_Z, AsterStructure.INSIDE_CLEARANCE, AsterTerrain.FRONT_APPROACH_Z))
	layout.append(game.core.global_position)
	layout.append(game.core.to_global(game.core.authored_bounds.position))
	layout.append(game.core.to_global(game.core.authored_bounds.end))
	layout.append(game.supply.global_position)
	layout.append(AsterOutpost.WAREHOUSE_CLEARANCE)
	layout.append(AsterRedCanyon.authored(Vector3(-8., 13.50, -7.80)))
	layout.append(Vector3(AsterTerrain.RAMP_START, AsterTerrain.RAMP_END, AsterTerrain.FRONT_Z))
	targets.assign([game.player, game.core])
	for wall: AsterStructure in game.walls:
		targets.append(wall)
		layout.append(wall.global_position)
		layout.append(wall.outward)
		layout.append(Vector3(float(wall.is_gate), float(wall.is_outwork), wall.ceiling))
	fixed = targets.size()
	for offset in offsets:
		layout.append(Vector3(offset.x, 0, offset.y))
	var perimeter := PackedVector3Array()
	for vertex: Vector2 in AsterCanyonFortress.OUTWORK_OUTLINE:
		var x := AsterRedCanyon.authored(Vector3(vertex.x, 0, 0)).x
		perimeter.append(Vector3(x, 0, AsterCanyonFortress.perimeter_depth(x)))
	pool.route_setup(layout, game.walls.size(), perimeter)
	game.get_world_3d().set_meta(&"swarm_routes", weakref(pool))

func advance(delta: float) -> void:
	if game.lost:
		return
	var state := PackedVector3Array()
	var player: AsterPlayer = game.player
	var lit := player.flashlight.visible or player._firing_visual > 0.
	state.append(player.global_position)
	state.append(Vector3(float(player.alive), .29 if player.prone else .56 if player.crouching else .92,
		game.daylight.visual_range(game.balance.ground_sight_range, false, lit)))
	for wall: AsterStructure in game.walls:
		state.append(Vector3(float(wall.blocking), wall.hp / wall.max_hp, float(wall.gate_open)))
	targets.resize(fixed)
	for robot: Node3D in game.engineering.robots + game.ammo_fleet.drones:
		if robot.hp > 0.:
			targets.append(robot)
			state.append(robot.global_position)
			state.append(robot.attack_position())
	var robots := targets.size() - fixed
	if is_instance_valid(game.garrison):
		for person: CharacterBody3D in game.garrison.combat.people:
			if is_instance_valid(person) and person.alive:
				targets.append(person)
				state.append(person.global_position)
				state.append(person.global_position + Vector3.UP * .86)
	var crew := targets.size() - fixed - robots
	for gun: AsterTurret in game.turrets:
		if is_instance_valid(gun.wall) and gun.hp > 0. and not gun.rebuilding:
			targets.append(gun)
			state.append(Vector3(game.walls.find(gun.wall), float(gun.direct_ramp), gun.site.ordinal))
			state.append(gun.attack_position())
	var ids := PackedInt64Array()
	for target in targets:
		ids.append(target.get_instance_id())
	var hits := pool.route_step(delta, state, ids, robots, crew)
	for i in range(0, hits.size(), 2):
		var target := targets[int(hits[i].x)]
		if not is_instance_valid(target):
			continue
		target.damage(hits[i].y, game.balance.melee_penetration)
		if target is AsterPlayer or (int(hits[i].x) >= fixed + robots and int(hits[i].x) < fixed + robots + crew):
			continue
		var point := hits[i + 1]
		if target is AsterStructure:
			point = target.closest_point(point)
		game.dust.impact(point)
