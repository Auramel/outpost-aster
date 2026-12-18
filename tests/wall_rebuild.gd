extends SceneTree

# --fixed-fps 60 --script tests/wall_rebuild.gd -- --automated [--baseline]
# --baseline runs only the reproduction against the pre-fix game pack.
const GAME := preload("res://scenes/outpost.tscn")
const Kind = AsterBug.Kind
const DT := 1.0 / 60.0
# Inside the solid portion of Outwork02, beyond the old central trigger.
const BREACH := Vector3(-12.4, .05, 19.0)
const CLEAR := Vector3(-12.4, .05, 34.0)

var game: Node
var engineer: AsterEngineer
var ground: AsterBug
var baseline := "--baseline" in OS.get_cmdline_user_args()
var failures := 0
var checks := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	seed(72)
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-rebuild-%s.cfg" % OS.get_process_id())
	game = GAME.instantiate()
	game.balance = game.balance.duplicate()
	game.balance.engineer_initial_count = 1
	root.add_child(game)
	game.set_physics_process(false)
	game.player.set_physics_process(false)
	game.assault.set_physics_process(false)
	engineer = game.engineering.robots[0]
	await physics_frame
	await physics_frame
	var wall: AsterStructure = game.get_node("Outwork02")
	await _reproduce(wall)
	if not baseline:
		await _occupants(wall)
		await _clearances()
	print("ASTER REBUILD baseline=", baseline, " checks=", checks, " failures=", failures)
	game.queue_free()
	await process_frame
	await process_frame
	OS.delay_msec(100)
	quit(int(failures > 0))

func _reproduce(wall: AsterStructure) -> void:
	wall.damage(wall.max_hp, INF)
	await physics_frame
	_check(not wall.blocking and wall._solid.collision_layer == 0, "destroyed wall opens")
	ground = game.assault.spawn_enemy(BREACH)
	ground.set_physics_process(false)
	ground.global_position = BREACH
	engineer.global_position = game.engineering._service_point(wall)
	engineer.set_task(wall, false, PackedVector3Array())
	var threshold: float = wall.max_hp * game.balance.wall_collision_fraction
	wall.repair(threshold - .04)
	await physics_frame
	engineer.tick(DT)
	wall.tick(DT)
	await physics_frame
	_check(engineer.working and wall.hp >= threshold, "engineer crossed the collision threshold")
	print("Outwork02 bug=", ground.global_position, " hp=", wall.hp, "/", wall.max_hp,
		" blocking=", wall.blocking, " layer=", wall._solid.collision_layer)
	_check(ground.global_position.is_equal_approx(BREACH) and ground.hp > 0.0, "bug stayed in breach")
	if baseline:
		_check(wall.blocking and wall._solid.collision_layer == AsterArt.SOLID, "original defect reproduced")
	else:
		_check(not wall.blocking and wall._solid.collision_layer == 0, "engineer waits for occupied flank")

func _occupants(wall: AsterStructure) -> void:
	game.engineering.work(wall, wall.max_hp * 3.0, true)
	wall.tick(DT)
	_check(wall.hp == wall.max_hp and not wall.blocking and not wall.supports_turret(),
		"manual work reaches full health without sealing the breach or enabling the turret")
	var home: Vector3 = game.player.global_position
	ground.global_position = CLEAR
	game.player.global_position = BREACH
	await physics_frame
	wall.tick(DT)
	_check(not wall.blocking, "player inside the flank")
	game.player.global_position = home
	var tank: AsterBug = game.assault.spawn_enemy(Vector3(-10.64, .05, 19), Kind.SUPER_TANK)
	tank.set_physics_process(false)
	await physics_frame
	wall.tick(DT)
	_check(not wall.blocking, "super tank body overlaps with its center outside")
	tank.global_position = CLEAR + Vector3.RIGHT * 6.0
	var flyer := game.assault.spawn_enemy(BREACH + Vector3.UP * 9.0, Kind.FLYER) as AsterFlyingBug
	flyer.set_physics_process(false)
	await physics_frame
	_check(wall._volume_clear(), "airborne flyer above the wall leaves it clear")
	flyer.global_position = BREACH
	await physics_frame
	_check(not wall._volume_clear(), "a live flyer crossing the breach blocks repair")
	flyer.ground_in_storm()
	await physics_frame
	_check(flyer.hp == 0.0 and wall._volume_clear(), "a fallen body leaves the breach clear")
	engineer.global_position = BREACH
	await physics_frame
	wall.tick(DT)
	_check(not wall.blocking, "engineer crossing the missing section")
	engineer.global_position = game.engineering._service_point(wall)
	ground.global_position = wall.global_position + wall.outward * ground._wall_standoff() + Vector3.UP * .05
	await physics_frame
	wall.tick(DT)
	_check(wall.blocking and wall._solid.collision_layer == AsterArt.SOLID and wall.supports_turret(),
		"clear section becomes solid in the same tick with attacker and engineer outside")

func _clearances() -> void:
	var count := 0
	for wall: AsterStructure in game.walls:
		if wall.authored_section.is_empty():
			continue
		count += 1
		# The approach code starts melee within .20 m of the nominal standoff.
		ground.global_position = wall.global_position + wall.outward * (ground._wall_standoff() + .18) + Vector3.UP * .05
		for spread: float in [-.4, 0.0, .4]:
			engineer.global_position = game.engineering._service_point(wall) + Vector3.RIGHT * spread
			await physics_frame
			_check(wall._volume_clear(), "%s attacker and service position %.1f" % [wall.name, spread])
	_check(count == 12, "all twelve authored walls checked")
	# Both flanks extend beyond the central trigger. The east buttress even
	# reaches past the contact plane, so a body intersection takes priority.
	for section: String in ["MainWall01", "MainWall07"]:
		var flank: AsterStructure = game.get_node(section)
		ground.global_position = Vector3(-30.64, .05, 9.94) if section == "MainWall01" else Vector3(35.04, .05, 13.27)
		await physics_frame
		_check(not flank._volume_clear(), "%s body intersects sloped flank" % section)
	ground.global_position = CLEAR
	engineer.global_position = game.engineering._parking_spot(engineer.parking_slot)
	var home: Vector3 = game.player.global_position
	for gate: AsterStructure in game.entry_gates:
		game.player.global_position = gate.global_position + Vector3.UP * .05
		await physics_frame
		_check(not gate._volume_clear(), "%s occupied" % gate.name)
		game.player.global_position = home
		await physics_frame
		_check(gate._volume_clear(), "%s clear" % gate.name)

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)
